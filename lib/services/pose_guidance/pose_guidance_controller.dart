// lib/services/pose_guidance/pose_guidance_controller.dart
//
// NEW FILE. Orchestrator for the real-time AI Pose Guidance feature.
//
// Pipeline per live frame:
//   CameraImage
//     -> PoseDetectorService   (33 MediaPipe/BlazePose landmarks)
//     -> PoseComparator        (per-body-part geometric deviation)
//     -> SimilarityCalculator  (0-100 overall + per-part scores)
//     -> RuleEngine            (local, instant — picks ONE message)
//     -> GuidanceGenerator     (dedup; optional rate-limited Groq polish)
//     -> AutoCaptureController (fires capture once score is sustained)
//
// Every one of those is an independently-testable, single-responsibility
// class (SOLID) — this controller's only job is wiring them together and
// exposing a small, Flutter-friendly surface (ChangeNotifier) to the
// screen. It is entirely opt-in: nothing in this file runs unless a
// screen explicitly calls `start()`, which only happens when the user
// taps the "AI Pose Guidance" control — see pose_recommendation_screen.
// The existing PoseService-based matching/capture flow is completely
// untouched and keeps working normally when this is off.
import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'auto_capture_controller.dart';
import 'body_part.dart';
import 'guidance_generator.dart';
import 'pose_comparator.dart';
import 'pose_detector_service.dart';
import 'pose_frame.dart';
import 'pose_smoothing.dart';
import 'rule_engine.dart';
import 'similarity_calculator.dart';

/// Explicit states for the live-guidance loop (spec: "implement proper
/// finite state machine"). Kept small and specific to what this
/// controller owns — the screen has its own higher-level capture-sequence
/// state machine (Idle/Listening/Countdown/Capturing/...); this one only
/// covers what happens *inside* a single "guide me into this pose" step,
/// and exists to make illegal transitions structurally hard: e.g. a frame
/// arriving while [captureReady] is being handled is simply dropped
/// (`_busy` guard) rather than able to fire a second auto-capture.
enum PoseGuidanceState {
  /// Not started, or a session just ended.
  idle,

  /// Started, reference loaded, waiting for the first live frame to be
  /// analyzed.
  searching,

  /// Actively comparing live frames to the reference and surfacing
  /// corrections.
  guiding,

  /// [AutoCaptureController] has fired; waiting for the caller to handle
  /// the capture and call [rearmAutoCapture]. No further auto-capture
  /// triggers can occur while in this state.
  captureReady,
}

class PoseGuidanceController extends ChangeNotifier {
  PoseGuidanceController({
    PoseDetectorService? detector,
    PoseComparator comparator = const PoseComparator(),
    SimilarityCalculator similarityCalculator = const SimilarityCalculator(),
    RuleEngine ruleEngine = const RuleEngine(),
    GuidanceGenerator? guidanceGenerator,
    PoseSmoother? smoother,
  })  : _detector = detector ?? PoseDetectorService(),
        _comparator = comparator,
        _similarityCalculator = similarityCalculator,
        _ruleEngine = ruleEngine,
        _guidanceGenerator = guidanceGenerator ?? GuidanceGenerator(),
        _smoother = smoother ?? PoseSmoother();

  final PoseDetectorService _detector;
  final PoseComparator _comparator;
  final SimilarityCalculator _similarityCalculator;
  final RuleEngine _ruleEngine;
  final GuidanceGenerator _guidanceGenerator;
  final PoseSmoother _smoother;
  AutoCaptureController _autoCapture = AutoCaptureController();

  // Compare poses at 10 FPS, not full camera FPS (spec: "compare poses
  // only at 10 FPS instead of camera FPS") — cheap enough to never drop
  // preview frames, and plenty fast for guidance a human can react to.
  // `feedCameraImage` is called from the camera's raw image stream (up to
  // 30 FPS); everything outside this window is a cheap no-op below.
  static const Duration _minFrameInterval = Duration(milliseconds: 100);
  DateTime _lastAnalysisAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;

  // UI only needs to repaint a few times a second to look perfectly smooth
  // to a person (spec: "update UI only every 300ms") — decoupled from the
  // 10 FPS analysis rate above so score-ring/overlay rebuilds don't churn
  // on every single comparison. A message change or an auto-capture
  // trigger both bypass this and notify immediately, since those are
  // discrete events the user is waiting on, not continuous values.
  static const Duration _minUiUpdateInterval = Duration(milliseconds: 300);
  DateTime _lastUiUpdateAt = DateTime.fromMillisecondsSinceEpoch(0);

  PoseFrame? _reference;
  PoseGuidanceState _state = PoseGuidanceState.idle;
  double _similarity = 0;
  Map<BodyPart, double> _partScores = const {};
  GuidanceResult? _guidance;
  VoidCallback? _onAutoCapture;

  bool get isActive => _state != PoseGuidanceState.idle;
  PoseGuidanceState get state => _state;
  bool get hasReference => _reference != null;
  double get similarity => _similarity;
  Map<BodyPart, double> get partScores => _partScores;
  GuidanceResult? get guidance => _guidance;

  /// Loads (or replaces) the reference pose from a user-picked image.
  /// Returns false if no pose could be detected in the photo.
  Future<bool> loadReference(String imagePath) async {
    final frame = await _detector.detectFromImageFile(imagePath);
    _reference = frame;
    _similarity = 0;
    _partScores = const {};
    _guidance = null;
    _guidanceGenerator.reset();
    // A new reference means any in-flight landmark smoothing/velocity
    // estimate from the previous pose is no longer meaningful continuity —
    // start the filters clean so they don't drag the first few live
    // frames of the new pose toward the old one.
    _smoother.reset();
    if (_state == PoseGuidanceState.captureReady) {
      _state = PoseGuidanceState.guiding;
    }
    notifyListeners();
    return frame != null;
  }

  /// Begins live guidance. [onAutoCapture] fires exactly once when the
  /// similarity score stays at/above [autoCaptureThreshold] for a short
  /// sustained window — the caller is responsible for actually taking the
  /// photo and, if there are more reference poses, calling [rearmAutoCapture]
  /// then [loadReference] for the next one.
  void start({
    required double autoCaptureThreshold,
    required VoidCallback onAutoCapture,
  }) {
    _onAutoCapture = onAutoCapture;
    _autoCapture = AutoCaptureController(threshold: autoCaptureThreshold);
    _smoother.reset();
    _state = PoseGuidanceState.searching;
    notifyListeners();
  }

  /// Stops live guidance (e.g. pose captured, session cancelled). Safe to
  /// call even if not started. Does not clear the loaded reference.
  void stop() {
    _state = PoseGuidanceState.idle;
    _onAutoCapture = null;
    notifyListeners();
  }

  void rearmAutoCapture() {
    _autoCapture.rearm();
    if (_state == PoseGuidanceState.captureReady) {
      _state = PoseGuidanceState.guiding;
    }
  }

  /// Lets the UI offer a manual "Capture now" fallback without waiting
  /// for the automatic threshold — useful if detection is struggling in
  /// poor lighting. Purely a convenience; does not touch the rule engine.
  void triggerManualCapture() {
    if (!isActive || _state == PoseGuidanceState.captureReady) return;
    _state = PoseGuidanceState.captureReady;
    _onAutoCapture?.call();
  }

  /// Feeds one live camera frame through the pipeline. No-ops (cheaply)
  /// when inactive, no reference is loaded yet, or a previous frame is
  /// still being analyzed — this is what keeps the feature from adding
  /// unnecessary per-frame work (requirement: smooth 20-30 FPS, avoid
  /// unnecessary computation).
  void feedCameraImage(
    CameraImage image,
    int sensorOrientation, {
    CameraLensDirection? lensDirection,
  }) {
    if (!isActive || _reference == null || _busy) return;
    // Never let a second detection overlap the first (also guards against
    // the state machine ever seeing two frames "in flight" at once — one
    // of the FSM's jobs is exactly to make that structurally impossible).
    if (_state == PoseGuidanceState.captureReady) return;
    final now = DateTime.now();
    if (now.difference(_lastAnalysisAt) < _minFrameInterval) return;
    _lastAnalysisAt = now;
    _busy = true;

    _detector
        .detectFromCameraImage(image, sensorOrientation, lensDirection: lensDirection)
        .then(_onLiveFrame)
        .catchError((_) {
      // A single bad frame shouldn't take guidance down — just skip it.
    }).whenComplete(() => _busy = false);
  }

  void _onLiveFrame(PoseFrame? rawLive) {
    final reference = _reference;
    if (rawLive == null || reference == null || !isActive) return;
    if (_state == PoseGuidanceState.searching) _state = PoseGuidanceState.guiding;

    // Smooth before anything else touches the landmarks — this is what
    // keeps the score and the chosen correction stable frame-to-frame
    // instead of chasing raw per-frame detector jitter.
    final live = _smoother.smooth(rawLive);

    final delta = _comparator.compare(reference, live);
    final similarityResult = _similarityCalculator.calculate(delta);
    _similarity = similarityResult.overallScore;
    _partScores = similarityResult.partScores;

    final decision = _ruleEngine.evaluate(
      delta: delta,
      overallScore: similarityResult.overallScore,
      captureThreshold: _autoCapture.threshold,
      referenceProximity: reference.proximity,
      liveProximity: live.proximity,
      liveConfidence: live.averageVisibility,
    );

    final changed = _guidanceGenerator.update(decision);
    var shouldNotify = false;
    if (changed != null) {
      _guidance = changed;
      _kickOffOptionalRewrite(changed);
      shouldNotify = true; // a message change is a discrete event — never delay it
    }

    final now = DateTime.now();
    if (now.difference(_lastUiUpdateAt) >= _minUiUpdateInterval) {
      _lastUiUpdateAt = now;
      shouldNotify = true;
    }
    if (shouldNotify) notifyListeners();

    if (_state == PoseGuidanceState.guiding && _autoCapture.feedScore(_similarity)) {
      _state = PoseGuidanceState.captureReady;
      notifyListeners(); // capture is imminent — always surface it immediately
      _onAutoCapture?.call();
    }
  }

  /// Fire-and-forget optional Groq polish — never awaited by the frame
  /// pipeline above, so a slow/failed network call can never affect
  /// real-time guidance.
  void _kickOffOptionalRewrite(GuidanceResult base) {
    _guidanceGenerator.maybeRewrite(base).then((rewritten) {
      if (rewritten == null) return;
      // Only apply if this is still the current message.
      if (_guidance?.message.id == rewritten.message.id) {
        _guidance = rewritten;
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _state = PoseGuidanceState.idle;
    unawaited(_detector.dispose());
    super.dispose();
  }
}
