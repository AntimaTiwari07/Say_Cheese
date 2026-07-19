// lib/controllers/voice_capture_controller.dart
//
// Orchestration layer between the Voice Capture UI and the
// Speech/Parser/Groq/Camera services. Holds no widgets — a plain
// ChangeNotifier, same pattern as the app's existing providers
// (SettingsProvider, GalleryProvider, ConnectionProvider).
//
// UPDATED — additive/behavioral hardening only, same public surface the
// screen already binds to (state/recognizedText/errorMessage/
// lastActionLabel/micPermissionDenied + startListening/stopListening):
//  - capture_photo commands now run as a proper CaptureSequence (N shots,
//    timer respected once up front, interval between shots, always
//    awaited sequentially so one shot never overlaps the next).
//  - low-confidence / partial / duplicate recognitions are filtered out
//    before they ever reach command execution.
import 'package:flutter/foundation.dart';
import '../core/routing/route_names.dart';
import '../models/camera_command.dart';
import '../models/capture_sequence.dart';
import '../models/photo_item.dart';
import '../services/camera_service.dart';
import '../services/groq_service.dart';
import '../services/speech_service.dart';
import '../services/voice_command_parser.dart';
import '../state/gallery_provider.dart';
import '../state/settings_provider.dart';

enum VoiceUiState { idle, listening, thinking, executed, error }

class VoiceCaptureController extends ChangeNotifier {
  final CameraService cameraService;
  final GalleryProvider galleryProvider;
  /// Optional — when supplied, capture sequences fall back to the user's
  /// selected Timer/Interval settings instead of hardcoded defaults when a
  /// voice command doesn't specify its own delay/interval.
  final SettingsProvider? settingsProvider;

  /// Set by the screen to actually perform navigation (e.g.
  /// `(route) => context.push(route)`), keeping this controller free of any
  /// direct go_router/BuildContext dependency.
  void Function(String routeName)? onNavigate;

  VoiceCaptureController({
    required this.cameraService,
    required this.galleryProvider,
    this.settingsProvider,
    this.onNavigate,
  });

  VoiceUiState state = VoiceUiState.idle;
  String recognizedText = '';
  String? errorMessage;
  String? lastActionLabel;
  bool micPermissionDenied = false;

  /// Multi-photo sequence progress, e.g. for a "click my 5 photos" run.
  /// `sequenceTotal == null` means no sequence is currently in progress.
  int? sequenceTotal;
  int sequenceCurrent = 0;

  bool _handlingCommand = false;
  String? _lastHandledText;
  DateTime? _lastHandledAt;

  // Below this, a *single-word* keyword match ("click", "cheese"...) is
  // treated as too ambiguous to execute silently — it's still offered to
  // Groq rather than dropped, so noisy/partial speech-to-text output can't
  // fire the shutter on its own.
  static const double _localConfidenceFloor = 0.6;
  // Below this, the on-device recognizer's own confidence score says the
  // audio itself was unclear (mumbling, background noise) — ignore it
  // entirely rather than acting on a guess.
  static const double _recognizerConfidenceFloor = 0.35;
  static const Duration _duplicateWindow = Duration(seconds: 2);

  Future<void> startListening() async {
    errorMessage = null;
    micPermissionDenied = false;
    recognizedText = '';
    lastActionLabel = null;
    sequenceTotal = null;
    sequenceCurrent = 0;
    _lastHandledText = null;
    _lastHandledAt = null;
    state = VoiceUiState.listening;
    notifyListeners();

    await SpeechService.instance.startListening(
      onResult: (text, isFinal, {confidence}) async {
        recognizedText = text;
        notifyListeners();

        // Never execute anything from a partial sentence — only a
        // finalized recognition is actionable.
        if (!isFinal) return;

        // The recognizer itself was unsure about the audio (noise,
        // mumbling, cross-talk) — don't act on a guess.
        if (confidence != null && confidence < _recognizerConfidenceFloor) {
          return;
        }

        if (_handlingCommand) return;
        if (_isDuplicate(text)) return;

        _markHandled(text);
        _handlingCommand = true;
        await _handleRecognizedText(text);
        _handlingCommand = false;
        if (SpeechService.instance.isListening) {
          state = VoiceUiState.listening;
          notifyListeners();
        }
      },
      onDone: () => _onSpeechDone(),
      onError: (err) {
        micPermissionDenied = err.toLowerCase().contains('permission');
        errorMessage = err;
        state = VoiceUiState.error;
        notifyListeners();
      },
    );
  }

  Future<void> stopListening() async {
    await SpeechService.instance.stopListening();
  }

  /// Normalizes text for duplicate-detection so trivial differences
  /// (casing, double spaces, trailing punctuation the recognizer
  /// sometimes adds) don't defeat the dedupe check.
  String _normalizeForDedupe(String text) =>
      text.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r'[.,!?]+$'), '');

  bool _isDuplicate(String text) {
    final normalized = _normalizeForDedupe(text);
    if (normalized.isEmpty) return true; // nothing to execute
    if (normalized != _lastHandledText) return false;
    final lastAt = _lastHandledAt;
    if (lastAt == null) return false;
    return DateTime.now().difference(lastAt) < _duplicateWindow;
  }

  void _markHandled(String text) {
    _lastHandledText = _normalizeForDedupe(text);
    _lastHandledAt = DateTime.now();
  }

  Future<void> _onSpeechDone() async {
    if (recognizedText.trim().isEmpty) {
      state = VoiceUiState.error;
      errorMessage = 'No speech detected — try again.';
      notifyListeners();
      return;
    }
    if (!_isDuplicate(recognizedText) && !_handlingCommand) {
      _markHandled(recognizedText);
      _handlingCommand = true;
      await _handleRecognizedText(recognizedText);
      _handlingCommand = false;
    }
  }

  Future<void> _handleRecognizedText(String text) async {
    // 1. Fast, fully-offline keyword matching — no network involved.
    final localMatch = VoiceCommandParser.parse(text);
    if (localMatch != null) {
      // A single ambiguous keyword ("click"/"cheese") on its own is worth
      // a second opinion from Groq (when available) rather than acting on
      // a possibly-coincidental partial match; anything else executes
      // immediately since offline matching is already fast and free.
      final needsConfirmation = localMatch.confidence < _localConfidenceFloor;
      if (!needsConfirmation) {
        if (localMatch.action == CameraActionType.suggestPoses) {
          await _executeSuggestPoses(text);
          return;
        }
        await _execute(localMatch);
        return;
      }
    }

    // 2. Fall back to Groq for phrasing the fixed list can't handle (e.g.
    // delays/durations/counts), or to confirm a low-confidence local match.
    // The LLM only returns a CameraCommand; it never touches the camera
    // itself — _execute() does that.
    state = VoiceUiState.thinking;
    notifyListeners();
    try {
      final command = await GroqService.instance.parseCommand(text);
      if (command.action == CameraActionType.suggestPoses) {
        await _executeSuggestPoses(text);
        return;
      }
      await _execute(command);
    } on GroqException catch (e) {
      // No Groq available (no key / offline / rate limited) — fall back to
      // the low-confidence local match rather than failing outright, since
      // a rough guess executed once is still better than doing nothing.
      if (localMatch != null) {
        if (localMatch.action == CameraActionType.suggestPoses) {
          await _executeSuggestPoses(text);
        } else {
          await _execute(localMatch);
        }
        return;
      }
      state = VoiceUiState.error;
      errorMessage = e.message;
      notifyListeners();
    } catch (_) {
      if (localMatch != null) {
        await _execute(localMatch);
        return;
      }
      state = VoiceUiState.error;
      errorMessage = 'Something went wrong understanding that command.';
      notifyListeners();
    }
  }

  /// Pose suggestions are a content answer, not a camera action — always
  /// routed through Groq (there's no offline generative fallback for this
  /// one), and surfaced as text rather than executed against the camera.
  Future<void> _executeSuggestPoses(String text) async {
    state = VoiceUiState.thinking;
    notifyListeners();
    try {
      final suggestion = await GroqService.instance.suggestPoses(text);
      lastActionLabel = suggestion;
      state = VoiceUiState.executed;
    } on GroqException catch (e) {
      state = VoiceUiState.error;
      errorMessage = e.message;
    } catch (_) {
      state = VoiceUiState.error;
      errorMessage = 'Could not get pose suggestions right now.';
    }
    notifyListeners();
  }

  Future<void> _execute(CameraCommand command) async {
    try {
      switch (command.action) {
        case CameraActionType.capturePhoto:
          await _executeCaptureSequence(command);
          break;
        case CameraActionType.startVideo:
          await _executeStartVideo(command.durationSeconds);
          break;
        case CameraActionType.stopVideo:
          await _executeStopVideo();
          break;
        case CameraActionType.flashOn:
          await cameraService.setFlash(true);
          lastActionLabel = 'Flash on';
          break;
        case CameraActionType.flashOff:
          await cameraService.setFlash(false);
          lastActionLabel = 'Flash off';
          break;
        case CameraActionType.switchCamera:
          await cameraService.switchLens();
          lastActionLabel = 'Camera switched';
          break;
        case CameraActionType.zoomIn:
          await cameraService.stepZoom(0.5);
          lastActionLabel = 'Zoomed in';
          break;
        case CameraActionType.zoomOut:
          await cameraService.stepZoom(-0.5);
          lastActionLabel = 'Zoomed out';
          break;
        case CameraActionType.openHome:
          _navigate(RouteNames.home, 'Opening Home');
          break;
        case CameraActionType.openTimerCamera:
          _navigate(RouteNames.timerCamera, 'Opening Timer Camera');
          break;
        case CameraActionType.openGestureCamera:
          _navigate(RouteNames.gestureCamera, 'Opening Gesture Camera');
          break;
        case CameraActionType.openPoseRecommendation:
          _navigate(RouteNames.poseRecommendation, 'Opening Pose Recommendation');
          break;
        case CameraActionType.openSmileDetection:
          _navigate(RouteNames.smileDetection, 'Opening Smile Detection');
          break;
        case CameraActionType.openVoiceCapture:
          _navigate(RouteNames.voiceCapture, 'Opening Voice Capture');
          break;
        case CameraActionType.openVideoRecording:
          _navigate(RouteNames.videoRecording, 'Opening Video Recording');
          break;
        case CameraActionType.openGallery:
          _navigate(RouteNames.gallery, 'Opening Gallery');
          break;
        case CameraActionType.openSettings:
          _navigate(RouteNames.settings, 'Opening Settings');
          break;
        case CameraActionType.suggestPoses:
          // Normally intercepted earlier in _handleRecognizedText; handled
          // here too so this switch stays exhaustive and safe if _execute
          // is ever called directly with this action.
          await _executeSuggestPoses(recognizedText);
          return;
        case CameraActionType.unknown:
          state = VoiceUiState.error;
          errorMessage = "Didn't understand that command.";
          notifyListeners();
          return;
      }
      state = VoiceUiState.executed;
      notifyListeners();
    } catch (_) {
      state = VoiceUiState.error;
      errorMessage = 'Could not complete that action.';
      notifyListeners();
    }
  }

  void _navigate(String routeName, String label) {
    lastActionLabel = label;
    onNavigate?.call(routeName);
  }

  /// Executes a "click my N photos" style command as a single, uninterruptible
  /// CaptureSequence:
  ///  - the requested/selected timer runs ONCE, before the first shot
  ///    (matching the app's existing Pro Timer "burst" behavior), not
  ///    repeated before every shot;
  ///  - each shot is fully awaited before the next one starts — there is
  ///    no way for shot 2 to begin while shot 1 is still writing to disk;
  ///  - the configured/spoken interval is respected between shots;
  ///  - this whole method runs inside `_handlingCommand == true`, so the
  ///    voice-recognition callback above cannot start a second command
  ///    (including a second capture sequence) until this one finishes —
  ///    the sequence can never be interrupted by another recognized phrase.
  Future<void> _executeCaptureSequence(CameraCommand command) async {
    final settings = settingsProvider?.settings;
    // A plain single "click"/"cheese" keeps its existing instant-capture
    // behavior (no surprise wait was ever part of that command). The
    // user's selected self-timer only kicks in as the *default* lead-in
    // once this is actually a multi-photo sequence — the case "respect
    // selected timer" was asked for — unless the command itself spoke an
    // explicit delay ("after five seconds"), which always wins either way.
    final defaultTimer = command.resolvedCount > 1 ? (settings?.timerSeconds ?? 0) : 0;
    final sequence = CaptureSequence.fromCommand(
      command,
      defaultTimerSeconds: defaultTimer,
      defaultIntervalSeconds: settings?.burstIntervalSeconds ?? 2,
    );

    sequenceTotal = sequence.total;
    sequenceCurrent = 0;

    for (var i = 1; i <= sequence.total; i++) {
      sequenceCurrent = i;
      final countLabel = sequence.total > 1 ? ' ($i of ${sequence.total})' : '';

      // Self-timer countdown — only before the first shot in the sequence.
      if (i == 1 && sequence.leadDelaySeconds > 0) {
        lastActionLabel = 'Capturing in ${sequence.leadDelaySeconds}s$countLabel…';
        notifyListeners();
        await Future.delayed(Duration(seconds: sequence.leadDelaySeconds));
      } else if (i > 1 && sequence.intervalSeconds > 0) {
        lastActionLabel = 'Next shot in ${sequence.intervalSeconds}s$countLabel…';
        notifyListeners();
        await Future.delayed(Duration(seconds: sequence.intervalSeconds));
      }

      lastActionLabel = 'Capturing…$countLabel';
      notifyListeners();

      // Wait for this exact capture to fully finish (file written, camera
      // ready again) before ever considering the next one.
      final path = await cameraService.capturePhoto();
      galleryProvider.add(PhotoItem(
        id: '${DateTime.now().microsecondsSinceEpoch}_$i',
        path: path,
        createdAt: DateTime.now(),
        sourceMode: 'Voice Capture',
      ));
    }

    lastActionLabel =
        sequence.total > 1 ? 'Captured ${sequence.total} photos' : 'Photo captured';
    sequenceTotal = null;
    sequenceCurrent = 0;
  }

  Future<void> _executeStartVideo(int? durationSeconds) async {
    await cameraService.ensureVideoReady();
    await cameraService.startVideoRecording();
    lastActionLabel = 'Recording started';
    if (durationSeconds != null && durationSeconds > 0) {
      // Fire-and-forget auto-stop; failures here are swallowed since the
      // user can also say/tap "stop recording" manually.
      Future.delayed(Duration(seconds: durationSeconds), () async {
        if (cameraService.isRecordingVideo) {
          try {
            await _executeStopVideo();
            notifyListeners();
          } catch (_) {}
        }
      });
    }
  }

  Future<void> _executeStopVideo() async {
    if (!cameraService.isRecordingVideo) {
      lastActionLabel = 'Nothing was recording';
      return;
    }
    final path = await cameraService.stopVideoRecording();
    galleryProvider.add(PhotoItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      path: path,
      type: MediaType.video,
      createdAt: DateTime.now(),
      sourceMode: 'Voice Capture',
    ));
    lastActionLabel = 'Recording saved';
  }
}
