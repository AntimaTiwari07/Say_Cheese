// lib/services/camera_service.dart
//
// UPDATED — additive only. Adds flash/zoom/switch-camera controls on top
// of the existing photo/video capture API, needed by Voice Capture's
// camera-command execution and its on-screen camera controls bar.
import 'dart:io';
import 'dart:ui';
import 'package:camera/camera.dart';
import 'package:path_provider/path_provider.dart';

class CameraService {
  CameraService._();
  static final CameraService instance = CameraService._();

  CameraController? controller;
  List<CameraDescription> _cameras = [];
  bool _initializing = false;
  bool _audioEnabled = false;
  CameraLensDirection _currentLens = CameraLensDirection.back;
  ImageFormatGroup? _imageFormatGroup;
  ResolutionPreset? _resolutionPreset;
  double _currentZoom = 1.0;
  bool _flashOn = false;

  bool get isReady => controller != null && controller!.value.isInitialized;
  bool get isRecordingVideo => controller?.value.isRecordingVideo ?? false;
  CameraLensDirection get currentLens => _currentLens;
  double get currentZoom => _currentZoom;
  bool get isFlashOn => _flashOn;

  static ImageFormatGroup get mlKitImageFormat =>
      Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888;

  static ImageFormatGroup get gestureImageFormat =>
      Platform.isAndroid ? ImageFormatGroup.yuv420 : ImageFormatGroup.bgra8888;

  /// Resolution preset for screens that run **continuous** on-device ML
  /// inference against the live camera stream (pose/face detection every
  /// frame), as opposed to screens that just show a preview and capture on
  /// demand. `ResolutionPreset.max` asks CameraX for the sensor's full
  /// resolution — often 4K+ — for *every single frame*, not just the shot
  /// that gets saved. When a Dart-side detector can't keep up with frames
  /// that large, Android's camera pipeline (ImageReader) starts queuing
  /// frames faster than they drain, which shows up to the user as
  /// stutter/lag ("buffering") and elevated CPU/battery draw. Capping
  /// continuous-analysis screens to 1080p keeps ML Kit input small enough
  /// to process in real time while still producing good-looking captures.
  /// Screens that don't run per-frame ML (timer, video, voice capture)
  /// are unaffected and keep using `max`.
  static const ResolutionPreset liveAnalysisResolutionPreset = ResolutionPreset.high;

  Future<void> initialize({
    CameraLensDirection lens = CameraLensDirection.back,
    bool enableAudio = false,
    ImageFormatGroup? imageFormatGroup,
    // `camera` uses CameraX on Android. `max` lets CameraX select the
    // highest photo resolution and highest supported video quality for the
    // physical lens instead of imposing a fixed 480p/720p ceiling.
    ResolutionPreset resolutionPreset = ResolutionPreset.max,
  }) async {
    final requestedFormat = imageFormatGroup ?? mlKitImageFormat;
    if (isReady &&
        _audioEnabled == enableAudio &&
        _currentLens == lens &&
        _imageFormatGroup == requestedFormat &&
        _resolutionPreset == resolutionPreset) {
      return;
    }
    if (isReady) {
      // Lens or audio mode changed — controller has to be recreated.
      await dispose();
    }
    if (_initializing) return;
    _initializing = true;
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        throw CameraException('noCamerasAvailable', 'No cameras found on device');
      }
      final camera = _cameras.firstWhere(
        (c) => c.lensDirection == lens,
        orElse: () => _cameras.first,
      );
      controller = CameraController(
        camera,
        resolutionPreset,
        enableAudio: enableAudio,
        imageFormatGroup: requestedFormat,
      );
      await controller!.initialize();
      _audioEnabled = enableAudio;
      _currentLens = lens;
      _imageFormatGroup = requestedFormat;
      _resolutionPreset = resolutionPreset;
      _currentZoom = 1.0;
      _flashOn = false;
    } finally {
      _initializing = false;
    }
  }

  /// Convenience for the Video Recording screen — ensures the shared
  /// controller has audio enabled, recreating it if necessary.
  Future<void> ensureVideoReady({CameraLensDirection lens = CameraLensDirection.back}) async {
    await initialize(
      lens: lens,
      enableAudio: true,
      resolutionPreset: ResolutionPreset.max,
    );
  }

  Future<Directory> _galleryDir() async {
    final documents = await getApplicationDocumentsDirectory();
    final dir = Directory('${documents.path}/Gallery');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Captures a photo and copies it into an app-local "Gallery" folder,
  /// mirroring the Python save_picture() -> Gallery/ behaviour.
  Future<String> capturePhoto() async {
    if (!isReady) {
      throw StateError('Camera not initialized');
    }
    final XFile file = await controller!.takePicture();
    final dir = await _galleryDir();
    final fileName = 'IMG_${DateTime.now().millisecondsSinceEpoch}.jpg';
    final savedPath = '${dir.path}/$fileName';
    await File(file.path).copy(savedPath);
    return savedPath;
  }

  /// Ports utils/actions.py's start_recording().
  Future<void> startVideoRecording() async {
    if (!isReady) throw StateError('Camera not initialized');
    if (isRecordingVideo) return;
    await controller!.startVideoRecording();
  }

  /// Ports utils/actions.py's stop_recording() -> saved file path.
  Future<String> stopVideoRecording() async {
    if (!isReady || !isRecordingVideo) {
      throw StateError('Not currently recording');
    }
    final XFile file = await controller!.stopVideoRecording();
    final dir = await _galleryDir();
    final fileName = 'VID_${DateTime.now().millisecondsSinceEpoch}.mp4';
    final savedPath = '${dir.path}/$fileName';
    await File(file.path).copy(savedPath);
    return savedPath;
  }

  // ---------------- Camera controls (Voice Capture requirements) ---------------- //

  Future<void> setFlash(bool on) async {
    if (!isReady) return;
    await controller!.setFlashMode(on ? FlashMode.torch : FlashMode.off);
    _flashOn = on;
  }

  Future<void> toggleFlash() => setFlash(!_flashOn);

  /// Switches between front/back camera, preserving the current
  /// audio-enabled state.
  Future<void> switchLens() async {
    final nextLens =
        _currentLens == CameraLensDirection.back ? CameraLensDirection.front : CameraLensDirection.back;
    final wasAudio = _audioEnabled;
    final imageFormatGroup = _imageFormatGroup;
    final resolutionPreset = _resolutionPreset ?? ResolutionPreset.max;
    await dispose();
    await initialize(
      lens: nextLens,
      enableAudio: wasAudio,
      imageFormatGroup: imageFormatGroup,
      resolutionPreset: resolutionPreset,
    );
  }

  /// Adjusts zoom by [delta] (positive = in, negative = out), clamped to
  /// the device's supported range.
  Future<void> stepZoom(double delta) async {
    if (!isReady) return;
    final min = await controller!.getMinZoomLevel();
    final max = await controller!.getMaxZoomLevel();
    _currentZoom = (_currentZoom + delta).clamp(min, max);
    await controller!.setZoomLevel(_currentZoom);
  }

  Future<void> setFocusPoint(Offset point) async {
    if (!isReady) return;
    await controller!.setFocusPoint(point);
    // Exposure metering follows focus point too, matching native camera UX.
    try {
      await controller!.setExposurePoint(point);
    } catch (_) {
      // Not all devices support a separate exposure point — ignore.
    }
  }

  // ---------------- Pro Timer Camera additions ---------------- //

  /// Explicit lens switch (used by the mode-aware Pro Timer Camera, which
  /// needs to request a specific lens rather than always toggling).
  Future<void> switchToLens(CameraLensDirection lens) async {
    if (_currentLens == lens && isReady) return;
    final wasAudio = _audioEnabled;
    final imageFormatGroup = _imageFormatGroup;
    final resolutionPreset = _resolutionPreset ?? ResolutionPreset.max;
    await dispose();
    await initialize(
      lens: lens,
      enableAudio: wasAudio,
      imageFormatGroup: imageFormatGroup,
      resolutionPreset: resolutionPreset,
    );
  }

  /// True Auto/On/Off flash mode support (voice capture's setFlash/toggleFlash
  /// stay as-is above; this is an additive superset for richer flash UI).
  Future<void> setFlashMode(FlashMode mode) async {
    if (!isReady) return;
    await controller!.setFlashMode(mode);
    _flashOn = mode != FlashMode.off;
  }

  Future<double> getMinExposureOffset() async {
    if (!isReady) return 0;
    return controller!.getMinExposureOffset();
  }

  Future<double> getMaxExposureOffset() async {
    if (!isReady) return 0;
    return controller!.getMaxExposureOffset();
  }

  Future<void> setExposureOffset(double offset) async {
    if (!isReady) return;
    await controller!.setExposureOffset(offset);
  }

  Future<void> pauseVideoRecordingIfActive() async {
    if (isReady && isRecordingVideo) {
      await controller!.pauseVideoRecording();
    }
  }

  Future<void> resumeVideoRecordingIfActive() async {
    if (isReady && isRecordingVideo) {
      await controller!.resumeVideoRecording();
    }
  }

  Future<void> dispose() async {
    await controller?.dispose();
    controller = null;
    _audioEnabled = false;
    _imageFormatGroup = null;
    _resolutionPreset = null;
    _flashOn = false;
  }
}
