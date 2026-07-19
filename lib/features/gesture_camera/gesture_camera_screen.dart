import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/photo_item.dart';
import '../../services/camera_service.dart';
import '../../services/gesture_service.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';

class GestureCameraScreen extends StatefulWidget {
  const GestureCameraScreen({super.key});

  @override
  State<GestureCameraScreen> createState() => _GestureCameraScreenState();
}

class _GestureCameraScreenState extends State<GestureCameraScreen> {
  final CameraService _cameraService = CameraService.instance;
  final GestureService _gestureService = GestureService.instance;

  bool _cameraReady = false;
  String? _error;
  String? _activeGesture;
  bool _isRecording = false;
  bool _gestureCaptureLatch = false;
  bool _switchingCamera = false;
  StreamSubscription? _sub;

  // Some devices/OEM camera stacks refuse to run video recording and the
  // gesture analysis stream at once (a real hardware/driver limitation, not
  // a bug we can patch around on Dart side). When that happens, the
  // "Closed_Fist" stop gesture can never be seen while recording, which
  // used to mean the only way out was force-closing the app. These two
  // things guarantee that can never happen again:
  //   1. A visible manual Stop button, always available while recording.
  //   2. A hard auto-stop timer as a last-resort safety net.
  bool _gestureStreamDuringRecording = false;
  Timer? _autoStopTimer;
  static const _maxGestureRecordingDuration = Duration(seconds: 60);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final statuses = await [Permission.camera, Permission.microphone].request();
    if (!statuses[Permission.camera]!.isGranted || !statuses[Permission.microphone]!.isGranted) {
      if (mounted) setState(() => _error = 'Camera permission denied');
      return;
    }
    try {
      await _cameraService.initialize(
        lens: CameraLensDirection.front,
        enableAudio: true,
        imageFormatGroup: CameraService.gestureImageFormat,
        resolutionPreset: ResolutionPreset.low,
      );
      await _gestureService.initialize();
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);

      await _startGestureStream();

      _sub = _gestureService.gestureStream.listen(_onGesture);
    } catch (e) {
      if (mounted) setState(() => _error = 'Gesture setup failed: $e');
    }
  }

  Future<void> _startGestureStream() async {
    final controller = _cameraService.controller;
    if (controller == null || !controller.value.isInitialized || controller.value.isStreamingImages) return;
    await controller.startImageStream((image) {
      _gestureService.submitFrame(image, controller.description.sensorOrientation);
    });
  }

  /// Keep gesture recognition inexpensive, but switch CameraX to its native
  /// maximum quality immediately before an actual photo/video capture.
  Future<void> _prepareHighQualityCapture() {
    return _cameraService.initialize(
      lens: _cameraService.currentLens,
      enableAudio: true,
      imageFormatGroup: CameraService.gestureImageFormat,
      resolutionPreset: ResolutionPreset.max,
    );
  }

  Future<void> _restoreGesturePreview() {
    return _cameraService.initialize(
      lens: _cameraService.currentLens,
      enableAudio: true,
      imageFormatGroup: CameraService.gestureImageFormat,
      resolutionPreset: ResolutionPreset.low,
    );
  }

  Future<void> _switchCamera() async {
    if (_switchingCamera) return;
    _switchingCamera = true;
    try {
      await _cameraService.controller?.stopImageStream();
      await _cameraService.switchLens();
      await _startGestureStream();
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not switch camera: $e');
    } finally {
      _switchingCamera = false;
    }
  }

  // Mirrors the gesture->action mapping in camera/camera.py exactly.
  Future<void> _onGesture(String gesture) async {
    if (!mounted) return;
    setState(() => _activeGesture = gesture);

    switch (gesture) {
      case 'Thumb_Up':
        if (!_gestureCaptureLatch) {
          _gestureCaptureLatch = true;
          await _captureFromGesture();
        }
        break;
      case 'ILoveYou':
        if (!_isRecording) await _startRecordingFromGesture();
        _gestureCaptureLatch = false;
        break;
      case 'Closed_Fist':
        if (_isRecording) await _stopRecordingFromGesture();
        _gestureCaptureLatch = false;
        break;
      case 'Pointing_Up':
        _gestureCaptureLatch = false;
        if (_isRecording) await _stopRecordingFromGesture();
        if (mounted) context.go('/gallery');
        break;
      default:
        _gestureCaptureLatch = false;
    }
  }

  Future<void> _captureFromGesture() async {
    try {
      // Stop the analysis stream briefly so takePicture() doesn't conflict
      // with the live imageStream on the same controller.
      await _cameraService.controller?.stopImageStream();
      await _prepareHighQualityCapture();
      final path = await _cameraService.capturePhoto();
      if (!mounted) return;
      context.read<GalleryProvider>().add(
            PhotoItem(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              path: path,
              createdAt: DateTime.now(),
              sourceMode: 'Gesture Camera',
            ),
          );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Captured via 👍 gesture')),
      );
    } catch (_) {
      // Ignore capture failures; gesture stream keeps running.
    } finally {
      if (mounted) {
        await _restoreGesturePreview();
        await _startGestureStream();
      }
    }
  }

  Future<void> _startRecordingFromGesture() async {
    try {
      await _cameraService.controller?.stopImageStream();
      await _prepareHighQualityCapture();
      final controller = _cameraService.controller;
      if (controller == null) throw StateError('Camera not ready');

      var streamedDuringRecording = false;
      try {
        // Ask the camera plugin to keep delivering analysis frames while
        // it records, so "Closed fist" can still be recognized and stop
        // the recording without ever needing to exit the app.
        await controller.startVideoRecording(
          onAvailable: (image) {
            _gestureService.submitFrame(image, controller.description.sensorOrientation);
          },
        );
        streamedDuringRecording = true;
      } on CameraException {
        // This device/driver can't combine video recording with a live
        // analysis stream. Fall back to a plain recording — the manual
        // Stop button and the auto-stop timer below still guarantee this
        // never hangs waiting for a gesture that can't be seen.
        await controller.startVideoRecording();
      }

      _autoStopTimer?.cancel();
      _autoStopTimer = Timer(_maxGestureRecordingDuration, () {
        if (_isRecording) _stopRecordingFromGesture();
      });

      if (mounted) {
        setState(() {
          _isRecording = true;
          _gestureStreamDuringRecording = streamedDuringRecording;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not start recording: $e');
      if (mounted) {
        await _restoreGesturePreview();
        await _startGestureStream();
      }
    }
  }

  Future<void> _stopRecordingFromGesture() async {
    _autoStopTimer?.cancel();
    _autoStopTimer = null;
    try {
      final path = await _cameraService.stopVideoRecording();
      if (!mounted) return;
      context.read<GalleryProvider>().add(
            PhotoItem(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              path: path,
              type: MediaType.video,
              createdAt: DateTime.now(),
              sourceMode: 'Gesture Camera',
            ),
          );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Recording saved')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save recording: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isRecording = false;
          _gestureStreamDuringRecording = false;
        });
        await _restoreGesturePreview();
        // If frames were already streaming via startVideoRecording's
        // onAvailable, the plugin stops that on its own when recording
        // stops — always (re)start the plain preview analysis stream here.
        await _startGestureStream();
      }
    }
  }

  @override
  void dispose() {
    _autoStopTimer?.cancel();
    _sub?.cancel();
    _cameraService.controller?.stopImageStream();
    _gestureService.deactivate();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final backendConnected = context.watch<ConnectionProvider>().isConnected;
    final isLive = (_cameraReady && _gestureService.isInitialized) || backendConnected;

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
                    label: _error ?? 'Hold a gesture in view — no need to\ntouch the screen.',
                    accent: AppColors.gestureAccent,
                  ),
          ),
          Column(
            children: [
              CameraTopBar(
                title: 'Gesture Camera',
                actions: [
                  CameraIconAction(
                    icon: Icons.cameraswitch_rounded,
                    onTap: _switchCamera,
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
              const Spacer(),
              if (_isRecording) _recordingBanner(),
              _gestureLegend(),
              const SizedBox(height: 28),
            ],
          ),
        ],
      ),
    );
  }

  Widget _recordingBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          const Icon(Icons.fiber_manual_record_rounded, color: Colors.redAccent, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _gestureStreamDuringRecording
                  ? 'Recording — show a closed fist to stop'
                  : 'Recording — tap Stop below to finish',
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          TextButton.icon(
            onPressed: _stopRecordingFromGesture,
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            icon: const Icon(Icons.stop_rounded, size: 18),
            label: const Text('Stop'),
          ),
        ],
      ),
    );
  }

  Widget _gestureLegend() {
    final items = [
      (Icons.thumb_up_alt_outlined, 'Thumbs up', 'Capture photo', 'Thumb_Up'),
      (Icons.front_hand_outlined, 'I Love You', 'Start recording', 'ILoveYou'),
      (Icons.back_hand_outlined, 'Closed fist', 'Stop recording', 'Closed_Fist'),
      (Icons.arrow_upward_rounded, 'Pointing up', 'Open gallery', 'Pointing_Up'),
    ];

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: items
            .map((item) {
              final active = _activeGesture == item.$4;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(item.$1,
                        color: active ? AppColors.mint : AppColors.gestureAccent, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(item.$2,
                          style: TextStyle(
                              color: active ? AppColors.mint : Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                    ),
                    Text(item.$3, style: const TextStyle(color: Color(0xFFAEAEB8), fontSize: 12)),
                  ],
                ),
              );
            })
            .toList(),
      ),
    );
  }
}
