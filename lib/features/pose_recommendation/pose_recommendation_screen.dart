import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/countdown_overlay.dart';
import '../../core/widgets/rule_of_thirds_grid.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/photo_item.dart';
import '../../services/camera_service.dart';
import '../../services/pose_service.dart';
import '../../services/pose_guidance/pose_guidance_controller.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';
import 'widgets/ai_guidance_overlay.dart';

/// Which screen of the Pose Recommendation flow is currently showing.
enum _PoseFlowPhase {
  setup, // pick reference photos + timer + count
  capturing, // auto pose-by-pose capture sequence
  review, // all photos captured — retake or save
}

/// How the reference pose is currently being displayed during capture.
/// Ignored while Shadow Overlay is on (that mode has its own rendering).
enum _PoseDisplayMode { fullScreen, corner }

/// One photo captured against one of the uploaded reference poses.
class _CapturedPose {
  final String id;
  final String path;
  final int refIndex; // index into _referencePaths this was matched against
  final double score;

  const _CapturedPose({
    required this.id,
    required this.path,
    required this.refIndex,
    required this.score,
  });
}

const List<int> _kTimerPresets = [2, 3, 5, 10];

class PoseRecommendationScreen extends StatefulWidget {
  const PoseRecommendationScreen({super.key});

  @override
  State<PoseRecommendationScreen> createState() => _PoseRecommendationScreenState();
}

class _PoseRecommendationScreenState extends State<PoseRecommendationScreen> {
  final CameraService _cameraService = CameraService.instance;
  final PoseService _poseService = PoseService.instance;
  final ImagePicker _imagePicker = ImagePicker();

  _PoseFlowPhase _phase = _PoseFlowPhase.setup;

  // ---- Setup ----
  final List<String> _referencePaths = [];
  int _timerSeconds = 3;
  bool _customTimer = false;
  int _photoCount = 1;

  // ---- Capture sequence ----
  List<_CapturedPose?> _slots = [];
  int? _activePoseIndex;
  int? _countdownValue;
  bool _cancelRequested = false;

  // ---- Live camera/scoring state (shared across setup->review) ----
  bool _cameraReady = false;
  String? _error;
  bool _analyzing = false;
  DateTime _lastAnalysis = DateTime.fromMillisecondsSinceEpoch(0);
  double _similarity = 0;

  // ---- Adaptive pose guide ----
  double? _smoothedProximity;
  PoseDistanceZone _distanceZone = PoseDistanceZone.unknown;
  _PoseDisplayMode _displayMode = _PoseDisplayMode.corner;
  bool _shadowOverlayEnabled = false;
  double _shadowOpacity = 0.35;
  bool _gridEnabled = false;

  // ---- AI Pose Guidance (new, opt-in feature) ----
  // Everything below only ever runs when the user switches this on in the
  // setup panel. Left off, the screen behaves exactly as before.
  final PoseGuidanceController _guidanceController = PoseGuidanceController();
  bool _aiGuidanceEnabled = false;
  double _aiCaptureThreshold = 90;
  Completer<void>? _aiCaptureCompleter;

  // ---- Review ----
  final Set<int> _selectedForRetake = {};

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _error = 'Camera permission denied');
      return;
    }
    try {
      await _cameraService.initialize(
        lens: CameraLensDirection.front,
        resolutionPreset: CameraService.liveAnalysisResolutionPreset,
      );
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
      await _cameraService.controller?.startImageStream(_onFrame);
    } catch (e) {
      if (mounted) setState(() => _error = 'Pose setup failed: $e');
    }
  }

  void _onFrame(CameraImage image) {
    final sensorOrientation = _cameraService.controller?.description.sensorOrientation ?? 0;

    // AI Pose Guidance (opt-in): runs at its own faster, self-throttled
    // rate independent of the 5fps gate below, but ONLY when the user has
    // switched it on — otherwise this is a single cheap boolean check and
    // everything below behaves exactly as it always has.
    if (_aiGuidanceEnabled) {
      _guidanceController.feedCameraImage(
        image,
        sensorOrientation,
        lensDirection: _cameraService.currentLens,
      );
    }

    if (_analyzing) return;
    final now = DateTime.now();
    if (now.difference(_lastAnalysis).inMilliseconds < 200) return; // ~5fps
    _lastAnalysis = now;
    _analyzing = true;

    _poseService.analyzeFrame(image, sensorOrientation).then((result) {
      if (result != null && mounted) {
        setState(() {
          _similarity = result.finalScore;
          final proximity = result.proximity;
          if (proximity != null) {
            // Light EMA smoothing so the far/close call doesn't jitter
            // frame-to-frame while the subject is roughly holding still.
            _smoothedProximity = _smoothedProximity == null
                ? proximity
                : (_smoothedProximity! * 0.75 + proximity * 0.25);
            _distanceZone = PoseService.classifyDistance(_smoothedProximity!, _distanceZone);
          }
        });
      }
    }).whenComplete(() => _analyzing = false);
  }

  /// Whether a newly-shown pose should default to the full-screen guide.
  /// Shadow Overlay has its own always-on rendering; an immediate-capture
  /// timer (0s) has no time to show a full screen before switching; and a
  /// subject already known to be close only ever needs the corner guide.
  bool get _shouldStartFullScreen =>
      !_shadowOverlayEnabled && _timerSeconds > 0 && _distanceZone != PoseDistanceZone.close;

  @override
  void dispose() {
    _cameraService.controller?.stopImageStream();
    _guidanceController.dispose();
    super.dispose();
  }

  // ==================== Setup ====================

  Future<void> _pickReferencePhotos() async {
    try {
      final picked = await _imagePicker.pickMultiImage();
      if (picked.isEmpty) return;
      setState(() {
        _referencePaths
          ..clear()
          ..addAll(picked.map((f) => f.path));
        _photoCount = _photoCount.clamp(1, _referencePaths.length);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open Gallery: $e')),
      );
    }
  }

  bool get _canStart => _referencePaths.isNotEmpty && _photoCount <= _referencePaths.length && _photoCount >= 1;

  void _startSession() {
    if (!_canStart) return;
    _slots = List<_CapturedPose?>.filled(_photoCount, null);
    _selectedForRetake.clear();
    _runSequence(List<int>.generate(_photoCount, (i) => i));
  }

  // ==================== Capture sequence ====================

  Future<void> _loadReferenceForIndex(int refIndex) async {
    try {
      await _poseService.loadReferenceFromImageFile(_referencePaths[refIndex]);
    } catch (_) {
      // Reference couldn't be analyzed — score will fall back to 0.
    }
  }

  /// AI Pose Guidance path for one slot: loads the reference into the
  /// guidance controller, shows live coaching, and waits for either the
  /// rule engine's auto-capture trigger, the user's manual "Capture" tap
  /// (see [_triggerManualAiCapture]), or a safety timeout — then captures
  /// exactly like the original flow. Only ever called when the user has
  /// switched AI Pose Guidance on; the original `_runCountdown`-based path
  /// above is untouched.
  Future<void> _runAiGuidedCapture(int slot) async {
    final loaded = await _guidanceController.loadReference(_referencePaths[slot]);
    if (_cancelRequested || !mounted) return;

    if (!loaded) {
      // No pose detected in this reference photo — fall back to the
      // normal timed flow for this pose so the session isn't blocked.
      await _runCountdown();
      if (_cancelRequested || !mounted) return;
      final path = await _capturePhoto();
      if (!mounted) return;
      setState(() {
        _slots[slot] = _CapturedPose(
          id: '${DateTime.now().microsecondsSinceEpoch}_$slot',
          path: path,
          refIndex: slot,
          score: _similarity,
        );
      });
      return;
    }

    setState(() => _countdownValue = null);
    final completer = Completer<void>();
    _aiCaptureCompleter = completer;
    _guidanceController.start(
      autoCaptureThreshold: _aiCaptureThreshold,
      onAutoCapture: () {
        if (!completer.isCompleted) completer.complete();
      },
    );

    // Safety timeout so poor lighting/detection can never strand the
    // session — the user can always tap "Capture" sooner via the overlay.
    await completer.future.timeout(const Duration(seconds: 60), onTimeout: () {});

    _guidanceController.stop();
    _aiCaptureCompleter = null;
    if (_cancelRequested || !mounted) return;

    final path = await _capturePhoto();
    final score = _guidanceController.similarity;
    if (!mounted) return;
    setState(() {
      _slots[slot] = _CapturedPose(
        id: '${DateTime.now().microsecondsSinceEpoch}_$slot',
        path: path,
        refIndex: slot,
        score: score,
      );
    });
  }

  /// Wired to the AI Guidance overlay's "Capture" button — lets the user
  /// capture immediately instead of waiting for the auto-capture
  /// threshold.
  void _triggerManualAiCapture() {
    final completer = _aiCaptureCompleter;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  Future<void> _runCountdown() async {
    if (_timerSeconds <= 0) {
      setState(() => _countdownValue = null);
      return;
    }
    // Second half of the timer, for subjects far enough that we started in
    // full-screen mode: switch down to the small corner guide so the last
    // moment before capture is spent checking live alignment, not staring
    // at a full-screen reference image.
    final halfMark = (_timerSeconds / 2).ceil();
    for (int v = _timerSeconds; v >= 1; v--) {
      if (_cancelRequested || !mounted) return;
      setState(() {
        _countdownValue = v;
        if (_displayMode == _PoseDisplayMode.fullScreen && v <= halfMark) {
          _displayMode = _PoseDisplayMode.corner;
        }
      });
      await Future.delayed(const Duration(seconds: 1));
    }
    if (mounted) setState(() => _countdownValue = null);
  }

  Future<String> _capturePhoto() async {
    String path = 'mock://pose-capture-${DateTime.now().microsecondsSinceEpoch}';
    try {
      if (_cameraReady) {
        await _cameraService.controller?.stopImageStream();
        path = await _cameraService.capturePhoto();
      }
    } catch (_) {
      // fall back to mock path
    } finally {
      await _cameraService.controller?.startImageStream(_onFrame);
    }
    return path;
  }

  /// Runs the "show pose -> countdown -> auto-capture" loop for the given
  /// slot indices (0-based positions matching both `_referencePaths` and
  /// `_slots`). Used for the initial session and, with a subset of
  /// indices, for retakes.
  Future<void> _runSequence(List<int> slotIndices) async {
    _cancelRequested = false;
    setState(() => _phase = _PoseFlowPhase.capturing);

    for (final slot in slotIndices) {
      if (_cancelRequested || !mounted) break;
      setState(() {
        _activePoseIndex = slot;
        _countdownValue = null;
        _displayMode = _shouldStartFullScreen ? _PoseDisplayMode.fullScreen : _PoseDisplayMode.corner;
      });

      if (_aiGuidanceEnabled) {
        // New AI Pose Guidance path — only reachable when the user has
        // switched the "AI Pose Guidance" control on in the setup panel.
        await _runAiGuidedCapture(slot);
      } else {
        // Original flow, unchanged.
        await _loadReferenceForIndex(slot);
        await _runCountdown();
        if (_cancelRequested || !mounted) break;

        final path = await _capturePhoto();
        final score = _similarity;
        if (!mounted) break;
        setState(() {
          _slots[slot] = _CapturedPose(
            id: '${DateTime.now().microsecondsSinceEpoch}_$slot',
            path: path,
            refIndex: slot,
            score: score,
          );
        });
      }
    }

    if (!mounted) return;
    setState(() {
      _activePoseIndex = null;
      _countdownValue = null;
      _phase = _PoseFlowPhase.review;
      // Suggest a retake for low-match shots by default — the user can
      // still uncheck/check any photo before deciding.
      for (final captured in _slots) {
        if (captured != null && captured.score < 60) {
          _selectedForRetake.add(captured.refIndex);
        }
      }
    });
  }

  // ==================== Review ====================

  void _toggleRetakeSelection(int slot) {
    setState(() {
      if (_selectedForRetake.contains(slot)) {
        _selectedForRetake.remove(slot);
      } else {
        _selectedForRetake.add(slot);
      }
    });
  }

  void _retakeSelected() {
    if (_selectedForRetake.isEmpty) return;
    final slots = _selectedForRetake.toList()..sort();
    _selectedForRetake.clear();
    _runSequence(slots);
  }

  void _saveAndFinish() {
    final gallery = context.read<GalleryProvider>();
    var savedCount = 0;
    for (final captured in _slots) {
      if (captured == null) continue;
      gallery.add(
        PhotoItem(
          id: captured.id,
          path: captured.path,
          createdAt: DateTime.now(),
          sourceMode: 'Pose Guide',
          score: captured.score,
        ),
      );
      savedCount++;
    }

    setState(() {
      _phase = _PoseFlowPhase.setup;
      _referencePaths.clear();
      _slots = [];
      _selectedForRetake.clear();
      _photoCount = 1;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved $savedCount photo${savedCount == 1 ? '' : 's'} to your gallery')),
    );
  }

  // ==================== Build ====================

  @override
  Widget build(BuildContext context) {
    final backendConnected = context.watch<ConnectionProvider>().isConnected;
    final isLive = _cameraReady || backendConnected;

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        children: [
          Positioned.fill(
            child: _cameraReady && _cameraService.controller != null
                ? FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _cameraService.controller!.value.previewSize?.height ?? 1,
                      height: _cameraService.controller!.value.previewSize?.width ?? 1,
                      child: CameraPreview(_cameraService.controller!),
                    ),
                  )
                : CameraPreviewPlaceholder(
                    label: _error ?? 'Upload a reference photo to get started.',
                    accent: AppColors.poseAccent,
                  ),
          ),
          if (_phase == _PoseFlowPhase.capturing && _activePoseIndex != null && _shadowOverlayEnabled)
            _buildShadowOverlay(_activePoseIndex!),
          if (_phase == _PoseFlowPhase.capturing && _gridEnabled)
            const Positioned.fill(child: IgnorePointer(child: RuleOfThirdsGrid())),
          if (_phase == _PoseFlowPhase.capturing && _activePoseIndex != null && !_shadowOverlayEnabled)
            _buildAdaptivePoseCard(_activePoseIndex!),
          if (_phase == _PoseFlowPhase.capturing && _countdownValue != null)
            CountdownOverlay(value: _countdownValue!),
          Column(
            children: [
              const CameraTopBar(title: 'Pose Guide'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBanner(isLive: isLive),
                ),
              ),
              if (_phase == _PoseFlowPhase.capturing) _buildGuideModeBadge(),
              if (_phase == _PoseFlowPhase.capturing) _buildProgressBar(),
              if (_phase == _PoseFlowPhase.capturing && _aiGuidanceEnabled)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: AiGuidanceOverlay(
                    controller: _guidanceController,
                    onCaptureNow: _triggerManualAiCapture,
                  ),
                ),
              const Spacer(),
              if (_phase == _PoseFlowPhase.capturing && _shadowOverlayEnabled) _buildShadowOpacityControl(),
              if (_phase == _PoseFlowPhase.setup) _buildSetupPanel(),
            ],
          ),
          if (_phase == _PoseFlowPhase.review) _buildReviewOverlay(),
        ],
      ),
    );
  }

  /// The reference pose during capture, automatically switching between a
  /// full-screen guide and a small corner overlay based on estimated
  /// camera distance (locked in per-pose in `_runSequence`/`_runCountdown`
  /// so it doesn't flip mid-shot), animating smoothly between the two.
  Widget _buildAdaptivePoseCard(int index) {
    final path = _referencePaths[index];
    final full = _displayMode == _PoseDisplayMode.fullScreen;
    final screenSize = MediaQuery.of(context).size;
    const cornerWidth = 110.0;
    const cornerHeight = 150.0;

    final top = full ? 92.0 : 84.0;
    final left = full ? 18.0 : screenSize.width - 16 - cornerWidth;
    final right = full ? 18.0 : 16.0;
    final height = full ? (screenSize.height - 92 - 140).clamp(160.0, screenSize.height) : cornerHeight;

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      top: top,
      left: left,
      right: right,
      height: height,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(full ? 22 : 16),
          border: Border.all(color: AppColors.poseAccent, width: full ? 3 : 2),
          image: DecorationImage(image: FileImage(File(path)), fit: BoxFit.cover),
          boxShadow: full
              ? const [BoxShadow(color: Colors.black54, blurRadius: 28, offset: Offset(0, 10))]
              : null,
        ),
        child: Align(
          alignment: Alignment.bottomRight,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(12)),
              child: Text(
                'Pose ${index + 1}/${_slots.length}',
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Shadow Overlay mode: the reference photo blended translucently over
  /// the whole live preview so the user can match the pose directly,
  /// instead of glancing between a live preview and a separate card.
  Widget _buildShadowOverlay(int index) {
    final path = _referencePaths[index];
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 350),
          opacity: _shadowOpacity,
          child: Image.file(File(path), fit: BoxFit.cover),
        ),
      ),
    );
  }

  Widget _buildShadowOpacityControl() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(16)),
        child: Row(
          children: [
            const Icon(Icons.layers_outlined, color: Colors.white70, size: 18),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: AppColors.poseAccent,
                  thumbColor: AppColors.poseAccent,
                  inactiveTrackColor: Colors.white24,
                ),
                child: Slider(
                  value: _shadowOpacity,
                  min: 0.1,
                  max: 0.6,
                  onChanged: (v) => setState(() => _shadowOpacity = v),
                ),
              ),
            ),
            SizedBox(
              width: 38,
              child: Text(
                '${(_shadowOpacity * 100).round()}%',
                textAlign: TextAlign.right,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Small label showing which pose-guide mode is currently active, so the
  /// automatic full-screen ↔ corner switch (or Shadow Overlay) never feels
  /// unexplained.
  Widget _buildGuideModeBadge() {
    final String label;
    final IconData icon;
    if (_shadowOverlayEnabled) {
      label = 'Shadow overlay';
      icon = Icons.layers_outlined;
    } else if (_displayMode == _PoseDisplayMode.fullScreen) {
      label = 'Full pose view';
      icon = Icons.fullscreen_rounded;
    } else {
      label = 'Corner guide';
      icon = Icons.crop_free_rounded;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Container(
            key: ValueKey(label),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(10)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: AppColors.poseAccent),
                const SizedBox(width: 5),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProgressBar() {
    final total = _slots.length;
    final current = (_activePoseIndex ?? 0) + 1;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Photo $current/$total',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: current / total,
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation(AppColors.poseAccent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSetupPanel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black87],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OutlinedButton.icon(
            onPressed: _pickReferencePhotos,
            icon: const Icon(Icons.add_photo_alternate_outlined, color: Colors.white),
            label: Text(
              _referencePaths.isEmpty
                  ? 'Upload reference photos'
                  : '${_referencePaths.length} reference photo${_referencePaths.length == 1 ? '' : 's'} selected',
              style: const TextStyle(color: Colors.white),
            ),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.poseAccent),
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
          if (_referencePaths.isNotEmpty) ...[
            const SizedBox(height: 10),
            _referenceThumbnails(),
            const SizedBox(height: 18),
            _label('Timer'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ..._kTimerPresets.map((s) {
                  final selected = !_customTimer && _timerSeconds == s;
                  return _chip(
                    label: '${s}s',
                    selected: selected,
                    onTap: () => setState(() {
                      _customTimer = false;
                      _timerSeconds = s;
                    }),
                  );
                }),
                _chip(
                  label: 'Custom',
                  selected: _customTimer,
                  onTap: () => setState(() {
                    _customTimer = true;
                    if (_kTimerPresets.contains(_timerSeconds)) _timerSeconds = 7;
                  }),
                ),
              ],
            ),
            if (_customTimer) ...[
              const SizedBox(height: 12),
              _stepperRow(
                label: 'Custom seconds',
                value: _timerSeconds,
                min: 1,
                max: 60,
                onChanged: (v) => setState(() => _timerSeconds = v),
              ),
            ],
            const SizedBox(height: 14),
            _stepperRow(
              label: 'Number of Photos',
              value: _photoCount,
              min: 1,
              max: _referencePaths.length,
              onChanged: (v) => setState(() => _photoCount = v),
            ),
            const SizedBox(height: 18),
            _label('Adaptive Pose Guide'),
            _toggleRow(
              label: 'Shadow Overlay',
              subtitle: 'Blend the reference pose translucently over the live preview.',
              value: _shadowOverlayEnabled,
              onChanged: (v) => setState(() => _shadowOverlayEnabled = v),
            ),
            if (_shadowOverlayEnabled) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.opacity_rounded, size: 16, color: Color(0xFF9A9AA6)),
                  Expanded(
                    child: Slider(
                      value: _shadowOpacity,
                      min: 0.1,
                      max: 0.6,
                      activeColor: AppColors.poseAccent,
                      inactiveColor: Colors.white24,
                      onChanged: (v) => setState(() => _shadowOpacity = v),
                    ),
                  ),
                  SizedBox(
                    width: 38,
                    child: Text(
                      '${(_shadowOpacity * 100).round()}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            _toggleRow(
              label: 'Rule-of-Thirds Grid',
              subtitle: 'Composition lines over the preview, in any guide mode.',
              value: _gridEnabled,
              onChanged: (v) => setState(() => _gridEnabled = v),
            ),
            const SizedBox(height: 8),
            _toggleRow(
              label: 'AI Pose Guidance',
              subtitle: 'Live coaching tips and auto-capture when your pose matches.',
              value: _aiGuidanceEnabled,
              onChanged: (v) => setState(() => _aiGuidanceEnabled = v),
            ),
            if (_aiGuidanceEnabled) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const Icon(Icons.center_focus_strong_rounded, size: 16, color: Color(0xFF9A9AA6)),
                  Expanded(
                    child: Slider(
                      value: _aiCaptureThreshold,
                      min: 70,
                      max: 98,
                      activeColor: AppColors.poseAccent,
                      inactiveColor: Colors.white24,
                      onChanged: (v) => setState(() => _aiCaptureThreshold = v),
                    ),
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${_aiCaptureThreshold.round()}%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _canStart ? _startSession : null,
              style: FilledButton.styleFrom(backgroundColor: AppColors.poseAccent),
              child: const Text('Start Pose Capture'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _referenceThumbnails() {
    return SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _referencePaths.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.file(File(_referencePaths[i]), width: 56, height: 64, fit: BoxFit.cover),
        ),
      ),
    );
  }

  Widget _buildReviewOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.88),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Review your photos',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18),
                      ),
                    ),
                    Text(
                      '${_selectedForRetake.length} selected',
                      style: const TextStyle(color: Color(0xFF9A9AA6), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Tap a photo to mark it for retake — low-match photos are pre-selected.',
                    style: TextStyle(color: Color(0xFF9A9AA6), fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.75,
                  ),
                  itemCount: _slots.length,
                  itemBuilder: (context, i) => _reviewTile(i),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _selectedForRetake.isEmpty ? null : _retakeSelected,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.poseAccent),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          _selectedForRetake.isEmpty
                              ? 'Retake Selected'
                              : 'Retake Selected (${_selectedForRetake.length})',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _saveAndFinish,
                        style: FilledButton.styleFrom(backgroundColor: AppColors.poseAccent),
                        child: const Text('No Retake · Save'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reviewTile(int slot) {
    final captured = _slots[slot];
    final selected = _selectedForRetake.contains(slot);
    final score = captured?.score ?? 0;
    final scoreColor = score >= 85
        ? AppColors.mint
        : score >= 60
            ? AppColors.warning
            : AppColors.danger;

    return GestureDetector(
      onTap: () => _toggleRetakeSelection(slot),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: captured != null && !captured.path.startsWith('mock://')
                ? Image.file(File(captured.path), fit: BoxFit.cover)
                : Container(
                    color: AppColors.charcoal,
                    child: const Icon(Icons.image_not_supported_outlined, color: Colors.white38),
                  ),
          ),
          Positioned(
            left: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(8)),
              child: Text(
                '${score.toStringAsFixed(0)}%',
                style: TextStyle(color: scoreColor, fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          Positioned(
            top: 6,
            right: 6,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? AppColors.poseAccent : Colors.black45,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Icon(
                selected ? Icons.check_rounded : null,
                size: 14,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFF9A9AA6), fontWeight: FontWeight.w700, fontSize: 12),
        ),
      );

  Widget _chip({required String label, required bool selected, required VoidCallback onTap}) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.poseAccent,
      backgroundColor: AppColors.slate,
      labelStyle: TextStyle(
        color: selected ? Colors.white : const Color(0xFF9A9AA6),
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide.none),
    );
  }

  Widget _toggleRow({
    required String label,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(color: Color(0xFF9A9AA6), fontSize: 11)),
            ],
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeColor: AppColors.poseAccent,
        ),
      ],
    );
  }

  Widget _stepperRow({
    required String label,
    required int value,
    required int min,
    required int max,
    required void Function(int) onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
        ),
        _roundIconButton(icon: Icons.remove_rounded, onTap: value > min ? () => onChanged(value - 1) : null),
        SizedBox(
          width: 40,
          child: Text(
            '$value',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ),
        _roundIconButton(icon: Icons.add_rounded, onTap: value < max ? () => onChanged(value + 1) : null),
      ],
    );
  }

  Widget _roundIconButton({required IconData icon, required VoidCallback? onTap}) {
    return Material(
      color: AppColors.slate,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 18, color: onTap == null ? Colors.white24 : Colors.white),
        ),
      ),
    );
  }
}
