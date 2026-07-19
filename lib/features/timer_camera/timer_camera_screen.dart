import 'dart:async';
// See also: models/capture_mode.dart — set `isLive: true` on the
// `timerCamera` entry so the Home grid badge matches this screen.
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/countdown_overlay.dart';
import '../../core/widgets/shutter_button.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/photo_item.dart';
import '../../services/camera_service.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';
import 'pro_timer_controller.dart';
import 'widgets/timer_settings_sheet.dart';

class TimerCameraScreen extends StatefulWidget {
  const TimerCameraScreen({super.key});

  @override
  State<TimerCameraScreen> createState() => _TimerCameraScreenState();
}

class _TimerCameraScreenState extends State<TimerCameraScreen> {
  final CameraService _cameraService = CameraService.instance;
  late final ProTimerController _seq = ProTimerController(onUpdate: () {
    if (mounted) setState(() {});
  });

  TimerCameraSettings _settings = const TimerCameraSettings(
    kind: TimerCaptureKind.photo,
    lens: CameraLensDirection.back,
    countdownSeconds: 3,
    photoCount: 5,
    clipDurationSeconds: 5,
    clipCount: 3,
    intervalSeconds: 0,
    flashMode: FlashMode.off,
  );

  bool _cameraReady = false;
  String? _cameraError;
  bool _switchingCamera = false;

  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _baseZoom = 1.0;
  Offset? _focusIndicator;
  Timer? _focusIndicatorTimer;

  bool _showExposureSlider = false;
  double _minExposure = 0;
  double _maxExposure = 0;
  double _exposure = 0;

  @override
  void initState() {
    super.initState();
    _syncControllerFromSettings();
    _initCamera(_settings.lens);
  }

  void _syncControllerFromSettings() {
    _seq.kind = _settings.kind;
    _seq.countdownSeconds = _settings.countdownSeconds;
    _seq.photoCount = _settings.photoCount;
    _seq.clipDurationSeconds = _settings.clipDurationSeconds;
    _seq.clipCount = _settings.clipCount;
    _seq.intervalSeconds = _settings.intervalSeconds;
  }

  Future<void> _initCamera(CameraLensDirection lens) async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _cameraError = 'Camera permission denied');
      return;
    }
    if (_settings.kind == TimerCaptureKind.video) {
      await Permission.microphone.request();
    }
    try {
      await _cameraService.initialize(lens: lens, enableAudio: _settings.kind == TimerCaptureKind.video);
      await _cameraService.setFlashMode(_settings.flashMode);
      await _refreshZoomAndExposureBounds();
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
    } catch (e) {
      if (mounted) setState(() => _cameraError = 'Camera unavailable: $e');
    }
  }

  Future<void> _refreshZoomAndExposureBounds() async {
    if (!_cameraService.isReady) return;
    final controller = _cameraService.controller!;
    try {
      _minZoom = await controller.getMinZoomLevel();
      _maxZoom = await controller.getMaxZoomLevel();
      _minExposure = await _cameraService.getMinExposureOffset();
      _maxExposure = await _cameraService.getMaxExposureOffset();
      _exposure = 0;
    } catch (_) {
      // Not all devices report these — keep defaults.
    }
  }

  @override
  void dispose() {
    _focusIndicatorTimer?.cancel();
    _seq.cancel();
    // Controller is shared via CameraService; leave it running for other
    // screens (Gesture/Smile/Pose) rather than disposing it here.
    super.dispose();
  }

  // ---------------- Settings sheet ---------------- //

  Future<void> _openSettings() async {
    final result = await showTimerSettingsSheet(context, _settings);
    if (result == null || !mounted) return;

    final lensChanged = result.lens != _settings.lens;
    final needsAudioNow = result.kind == TimerCaptureKind.video;
    final hadAudio = _settings.kind == TimerCaptureKind.video;
    final flashChanged = result.flashMode != _settings.flashMode;

    setState(() => _settings = result);
    _syncControllerFromSettings();

    if (lensChanged || needsAudioNow != hadAudio) {
      setState(() => _cameraReady = false);
      await _initCamera(result.lens);
    } else if (flashChanged) {
      await _cameraService.setFlashMode(result.flashMode);
    }
  }

  Future<void> _switchLens() async {
    if (_switchingCamera || _seq.isRunning) return;
    final nextLens = _settings.lens == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
    setState(() {
      _switchingCamera = true;
      _settings = _settings.copyWith(lens: nextLens);
    });
    await _cameraService.switchToLens(nextLens);
    await _cameraService.setFlashMode(_settings.flashMode);
    await _refreshZoomAndExposureBounds();
    if (mounted) {
      setState(() {
        _cameraReady = _cameraService.isReady;
        _switchingCamera = false;
      });
    }
  }

  Future<void> _cycleFlash() async {
    const order = [FlashMode.off, FlashMode.auto, FlashMode.always];
    final next = order[(order.indexOf(_settings.flashMode) + 1) % order.length];
    setState(() => _settings = _settings.copyWith(flashMode: next));
    await _cameraService.setFlashMode(next);
  }

  IconData get _flashIcon {
    switch (_settings.flashMode) {
      case FlashMode.auto:
        return Icons.flash_auto_rounded;
      case FlashMode.always:
      case FlashMode.torch:
        return Icons.flash_on_rounded;
      case FlashMode.off:
        return Icons.flash_off_rounded;
    }
  }

  // ---------------- Zoom / focus / exposure ---------------- //

  void _onScaleStart(ScaleStartDetails details) {
    _baseZoom = _cameraService.currentZoom;
  }

  Future<void> _onScaleUpdate(ScaleUpdateDetails details) async {
    if (!_cameraReady || _maxZoom <= _minZoom) return;
    final newZoom = (_baseZoom * details.scale).clamp(_minZoom, _maxZoom);
    await _cameraService.controller?.setZoomLevel(newZoom);
  }

  Future<void> _onTapToFocus(TapUpDetails details, Size size) async {
    if (!_cameraReady) return;
    final dx = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
    final dy = (details.localPosition.dy / size.height).clamp(0.0, 1.0);
    await _cameraService.setFocusPoint(Offset(dx, dy));
    _focusIndicatorTimer?.cancel();
    setState(() => _focusIndicator = details.localPosition);
    _focusIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusIndicator = null);
    });
  }

  Future<void> _setExposure(double value) async {
    setState(() => _exposure = value);
    await _cameraService.setExposureOffset(value);
  }

  // ---------------- Capture sequence ---------------- //

  void _startSequence() {
    if (_seq.isRunning || !_cameraReady) return;
    _seq.start(
      TimerSequenceCallbacks(
        capturePhoto: _capturePhoto,
        startRecording: () => _cameraService.startVideoRecording(),
        stopRecording: _stopRecordingAndSave,
        pauseRecording: () => _cameraService.pauseVideoRecordingIfActive(),
        resumeRecording: () => _cameraService.resumeVideoRecordingIfActive(),
      ),
    );
  }

  Future<void> _capturePhoto(int index) async {
    String path = 'mock://timer-capture-$index';
    try {
      path = await _cameraService.capturePhoto();
    } catch (_) {
      // Fall back to mock path so the sequence never breaks.
    }
    if (!mounted) return;
    context.read<GalleryProvider>().add(
          PhotoItem(
            id: '${DateTime.now().microsecondsSinceEpoch}_$index',
            path: path,
            createdAt: DateTime.now(),
            sourceMode: 'Timer Camera',
          ),
        );
  }

  Future<void> _stopRecordingAndSave(int index) async {
    String path = 'mock://timer-clip-$index';
    try {
      path = await _cameraService.stopVideoRecording();
    } catch (_) {
      // Fall back to mock path so the sequence never breaks.
    }
    if (!mounted) return;
    context.read<GalleryProvider>().add(
          PhotoItem(
            id: '${DateTime.now().microsecondsSinceEpoch}_$index',
            path: path,
            type: MediaType.video,
            createdAt: DateTime.now(),
            sourceMode: 'Timer Camera',
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final backendConnected = context.watch<ConnectionProvider>().isConnected;
    final isLive = _cameraReady || backendConnected;

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = Size(constraints.maxWidth, constraints.maxHeight);
                return GestureDetector(
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  onTapUp: (d) => _onTapToFocus(d, size),
                  child: _cameraReady && _cameraService.controller != null
                      ? _LiveCameraPreview(controller: _cameraService.controller!)
                      : CameraPreviewPlaceholder(
                          label: _cameraError ?? 'Starting camera…',
                          accent: AppColors.timerAccent,
                        ),
                );
              },
            ),
          ),
          if (_focusIndicator != null)
            Positioned(
              left: _focusIndicator!.dx - 28,
              top: _focusIndicator!.dy - 28,
              child: const _FocusRing(),
            ),
          if (_seq.phase == TimerSeqPhase.countdown && _seq.countdownValue != null)
            CountdownOverlay(value: _seq.countdownValue!),
          if (_seq.phase == TimerSeqPhase.recording) _buildRecordingBadge(),
          if (_seq.isPaused) _buildPausedBadge(),
          Column(
            children: [
              CameraTopBar(
                title: 'Timer Camera',
                actions: [
                  CameraIconAction(
                    icon: _flashIcon,
                    active: _settings.flashMode != FlashMode.off,
                    activeColor: AppColors.sunflower,
                    onTap: _seq.isRunning ? () {} : _cycleFlash,
                  ),
                  CameraIconAction(
                    icon: Icons.exposure_rounded,
                    active: _showExposureSlider,
                    onTap: () => setState(() => _showExposureSlider = !_showExposureSlider),
                  ),
                  CameraIconAction(
                    icon: Icons.cameraswitch_rounded,
                    onTap: _switchLens,
                  ),
                  CameraIconAction(
                    icon: Icons.tune_rounded,
                    onTap: _seq.isRunning ? () {} : _openSettings,
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: StatusBanner(isLive: isLive),
                ),
              ),
              if (_seq.isRunning) _buildProgressBar(),
              const Spacer(),
              if (_showExposureSlider) _buildExposureSlider(),
              _buildControls(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecordingBadge() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 56),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.fiber_manual_record, color: Colors.white, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    'REC ${_seq.recordingRemaining ?? _seq.clipDurationSeconds}s',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPausedBadge() {
    return const Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: _PausedBanner(),
        ),
      ),
    );
  }

  Widget _buildProgressBar() {
    final total = _seq.totalItems;
    final current = _seq.currentItem.clamp(1, total);
    final noun = _seq.kind == TimerCaptureKind.photo ? 'Photo' : 'Clip';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$noun $current/$total',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: current / total,
              minHeight: 6,
              backgroundColor: Colors.white24,
              valueColor: const AlwaysStoppedAnimation(AppColors.timerAccent),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExposureSlider() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Row(
        children: [
          const Icon(Icons.exposure_rounded, color: Colors.white, size: 16),
          Expanded(
            child: Slider(
              value: _exposure.clamp(_minExposure, _maxExposure == _minExposure ? _minExposure + 1 : _maxExposure),
              min: _minExposure,
              max: _maxExposure == _minExposure ? _minExposure + 1 : _maxExposure,
              activeColor: AppColors.timerAccent,
              onChanged: _setExposure,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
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
        children: [
          if (!_seq.isRunning)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _settings.kind == TimerCaptureKind.photo ? Icons.photo_camera_rounded : Icons.videocam_rounded,
                  color: AppColors.timerAccent,
                  size: 16,
                ),
                const SizedBox(width: 6),
                Text(
                  _settings.kind == TimerCaptureKind.photo
                      ? '${_settings.countdownSeconds == 0 ? "No timer" : "${_settings.countdownSeconds}s"} · ${_settings.photoCount} photo${_settings.photoCount > 1 ? "s" : ""}'
                      : '${_settings.countdownSeconds == 0 ? "No timer" : "${_settings.countdownSeconds}s"} · ${_settings.clipCount} clip${_settings.clipCount > 1 ? "s" : ""} · ${_settings.clipDurationSeconds}s',
                  style: const TextStyle(color: Color(0xFF9A9AA6), fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              SizedBox(
                width: 48,
                child: _seq.isRunning
                    ? IconButton(
                        onPressed: () => _seq.cancel(),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      )
                    : null,
              ),
              ShutterButton(
                onTap: _startSequence,
                isBusy: _seq.isRunning && !_seq.isPaused,
                isRecording: _seq.phase == TimerSeqPhase.recording,
              ),
              SizedBox(
                width: 48,
                child: _seq.isRunning
                    ? IconButton(
                        onPressed: () => _seq.isPaused ? _seq.resume() : _seq.pause(),
                        icon: Icon(
                          _seq.isPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                          color: Colors.white,
                        ),
                      )
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fills the viewport with the live camera feed, same footprint as
/// CameraPreviewPlaceholder so layout/animations are unaffected.
class _LiveCameraPreview extends StatelessWidget {
  final CameraController controller;

  const _LiveCameraPreview({required this.controller});

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: controller.value.previewSize?.height ?? 1,
        height: controller.value.previewSize?.width ?? 1,
        child: CameraPreview(controller),
      ),
    );
  }
}

class _FocusRing extends StatelessWidget {
  const _FocusRing();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1.3, end: 1.0),
      duration: const Duration(milliseconds: 250),
      builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
      child: Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
      ),
    );
  }
}

class _PausedBanner extends StatelessWidget {
  const _PausedBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: const Text(
        'Paused',
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16),
      ),
    );
  }
}
