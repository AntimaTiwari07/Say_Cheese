import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/shutter_button.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/photo_item.dart';
import '../../services/camera_service.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';

class VideoRecordingScreen extends StatefulWidget {
  const VideoRecordingScreen({super.key});

  @override
  State<VideoRecordingScreen> createState() => _VideoRecordingScreenState();
}

class _VideoRecordingScreenState extends State<VideoRecordingScreen> {
  bool _recording = false;
  bool _busy = false;
  Duration _elapsed = Duration.zero;
  Timer? _timer;

  final CameraService _cameraService = CameraService.instance;
  bool _cameraReady = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final camStatus = await Permission.camera.request();
    final micStatus = await Permission.microphone.request();
    if (!camStatus.isGranted) {
      if (mounted) setState(() => _error = 'Camera permission denied');
      return;
    }
    if (!micStatus.isGranted) {
      // Recording still works without audio; just note it.
      if (mounted) setState(() => _error = 'Microphone permission denied — recording without audio');
    }
    try {
      // Video needs its own audio-enabled controller instance; this may
      // briefly reinitialize the shared camera if another screen left it
      // running without audio.
      await _cameraService.ensureVideoReady();
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
    } catch (e) {
      if (mounted) setState(() => _error = 'Camera unavailable: $e');
    }
  }

  Future<void> _toggleRecording() async {
    if (_busy || !_cameraReady) return;
    setState(() => _busy = true);

    try {
      if (!_recording) {
        await _cameraService.startVideoRecording();
        setState(() {
          _recording = true;
          _elapsed = Duration.zero;
        });
        _timer = Timer.periodic(const Duration(seconds: 1), (_) {
          setState(() => _elapsed += const Duration(seconds: 1));
        });
      } else {
        _timer?.cancel();
        final path = await _cameraService.stopVideoRecording();
        setState(() => _recording = false);
        if (!mounted) return;
        context.read<GalleryProvider>().add(
              PhotoItem(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                path: path,
                type: MediaType.video,
                createdAt: DateTime.now(),
                sourceMode: 'Video',
              ),
            );
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Recording saved to Gallery')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recording failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _format(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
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
                    label: _error ?? 'Use the "I Love You" gesture to start,\n"Closed Fist" to stop.',
                    accent: AppColors.videoAccent,
                  ),
          ),
          Column(
            children: [
              CameraTopBar(
                title: 'Video',
                actions: [
                  if (_recording)
                    Container(
                      margin: const EdgeInsets.only(left: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.fiber_manual_record, color: Colors.white, size: 12),
                          const SizedBox(width: 6),
                          Text(_format(_elapsed),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
                        ],
                      ),
                    ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Align(alignment: Alignment.centerLeft, child: StatusBanner(isLive: isLive)),
              ),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(bottom: 32),
                child: ShutterButton(
                  onTap: _toggleRecording,
                  isRecording: _recording,
                  isBusy: _busy,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
