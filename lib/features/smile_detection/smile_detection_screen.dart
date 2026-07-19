import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/status_banner.dart';
import '../../models/photo_item.dart';
import '../../services/camera_service.dart';
import '../../services/smile_service.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';

class SmileDetectionScreen extends StatefulWidget {
  const SmileDetectionScreen({super.key});

  @override
  State<SmileDetectionScreen> createState() => _SmileDetectionScreenState();
}

class _SmileDetectionScreenState extends State<SmileDetectionScreen> {
  bool _enabled = true;

  final CameraService _cameraService = CameraService.instance;
  final SmileService _smileService = SmileService.instance;

  bool _cameraReady = false;
  String? _error;
  bool _analyzing = false;
  bool _capturing = false;
  DateTime _lastAnalysis = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _error = 'Camera permission denied');
      return;
    }
    try {
      await _cameraService.initialize(
        lens: CameraLensDirection.front,
        imageFormatGroup: CameraService.mlKitImageFormat,
        resolutionPreset: CameraService.liveAnalysisResolutionPreset,
      );
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
      await _startImageStream();
    } catch (e) {
      if (mounted) setState(() => _error = 'Smile detection setup failed: $e');
    }
  }

  void _onFrame(CameraImage image) {
    if (!_enabled || _analyzing || _capturing) return;
    final now = DateTime.now();
    if (now.difference(_lastAnalysis).inMilliseconds < 150) return; // ~6fps
    _lastAnalysis = now;
    _analyzing = true;

    final controller = _cameraService.controller;
    final sensorOrientation = controller?.description.sensorOrientation ?? 0;
    _smileService.checkFrame(
      image,
      sensorOrientation,
      lensDirection: controller?.description.lensDirection,
      deviceOrientation: controller?.value.deviceOrientation,
    ).then((shouldCapture) {
      if (shouldCapture) _captureOnSmile();
    }).whenComplete(() => _analyzing = false);
  }

  Future<void> _startImageStream() async {
    final controller = _cameraService.controller;
    if (controller != null && controller.value.isInitialized && !controller.value.isStreamingImages) {
      await controller.startImageStream(_onFrame);
    }
  }

  Future<void> _captureOnSmile() async {
    _capturing = true;
    try {
      await _cameraService.controller?.stopImageStream();
      final path = await _cameraService.capturePhoto();
      if (!mounted) return;
      context.read<GalleryProvider>().add(
            PhotoItem(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              path: path,
              createdAt: DateTime.now(),
              sourceMode: 'Smile Capture',
            ),
          );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Captured — nice smile! 😄')),
      );
    } catch (_) {
      // Ignore capture failures; keep watching for the next smile.
    } finally {
      if (mounted) await _startImageStream();
      _capturing = false;
    }
  }

  @override
  void dispose() {
    _cameraService.controller?.stopImageStream();
    super.dispose();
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
                    label: _error ?? 'Smile naturally — a photo is taken\nautomatically when detected.',
                    accent: AppColors.smileAccent,
                  ),
          ),
          Column(
            children: [
              CameraTopBar(
                title: 'Smile Capture',
                actions: [
                  Switch(
                    value: _enabled,
                    onChanged: (v) => setState(() => _enabled = v),
                    activeColor: AppColors.smileAccent,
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
              _statusPill(),
              const SizedBox(height: 40),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusPill() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: (_enabled ? AppColors.smileAccent : AppColors.slate).withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _enabled ? AppColors.smileAccent : AppColors.slate),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _enabled ? Icons.emoji_emotions_rounded : Icons.emoji_emotions_outlined,
            color: _enabled ? AppColors.smileAccent : const Color(0xFF9A9AA6),
          ),
          const SizedBox(width: 10),
          Text(
            _enabled ? 'Watching for smiles…' : 'Smile detection paused',
            style: TextStyle(
              color: _enabled ? AppColors.smileAccent : const Color(0xFF9A9AA6),
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
