import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import '../../controllers/voice_capture_controller.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/camera_preview_placeholder.dart';
import '../../core/widgets/camera_top_bar.dart';
import '../../core/widgets/status_banner.dart';
import '../../services/camera_service.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';
import '../../state/settings_provider.dart';

class VoiceCaptureScreen extends StatefulWidget {
  const VoiceCaptureScreen({super.key});

  @override
  State<VoiceCaptureScreen> createState() => _VoiceCaptureScreenState();
}

class _VoiceCaptureScreenState extends State<VoiceCaptureScreen> with SingleTickerProviderStateMixin {
  final CameraService _cameraService = CameraService.instance;
  late final VoiceCaptureController _controller;
  late final AnimationController _pulse;

  bool _cameraReady = false;
  String? _cameraError;

  @override
  void initState() {
    super.initState();
    _controller = VoiceCaptureController(
      cameraService: _cameraService,
      galleryProvider: context.read<GalleryProvider>(),
      settingsProvider: context.read<SettingsProvider>(),
    )..addListener(_onControllerChanged);
    _controller.onNavigate = (routeName) {
      if (mounted) context.push(routeName);
    };
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat();
    _initCamera();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _initCamera() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) setState(() => _cameraError = 'Camera permission denied');
      return;
    }
    try {
      await _cameraService.initialize();
      if (mounted) setState(() => _cameraReady = _cameraService.isReady);
    } catch (e) {
      if (mounted) setState(() => _cameraError = 'Camera unavailable: $e');
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _controller.stopListening();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _onMicTap() async {
    if (_controller.state == VoiceUiState.listening) {
      await _controller.stopListening();
    } else {
      await _controller.startListening();
    }
  }

  @override
  Widget build(BuildContext context) {
    final backendConnected = context.watch<ConnectionProvider>().isConnected;
    final isLive = _cameraReady || backendConnected;
    final wakeWord = context.watch<SettingsProvider>().settings.wakeWord;

    return Scaffold(
      backgroundColor: AppColors.ink,
      body: Stack(
        children: [
          Positioned.fill(child: _buildCameraLayer()),
          SafeArea(
            child: Column(
              children: [
                const CameraTopBar(title: 'Voice Capture'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Align(alignment: Alignment.centerLeft, child: StatusBanner(isLive: isLive)),
                ),
                const SizedBox(height: 10),
                _cameraControlsBar(),
                if (_controller.micPermissionDenied) _permissionDeniedBanner(),
                const Spacer(),
                if (_controller.errorMessage != null && !_controller.micPermissionDenied)
                  _errorBanner(_controller.errorMessage!),
                _aiStatusIndicator(),
                const SizedBox(height: 10),
                _recognizedTextCard(),
                const SizedBox(height: 22),
                _listeningIndicator(),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Text(
                    _controller.state == VoiceUiState.listening
                        ? 'Listening…'
                        : 'Tap the mic and try "$wakeWord", "click my 5 photos", "make a video of 3 sec", "open gesture camera", or "suggest me some poses"',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
                const SizedBox(height: 22),
                _micButton(),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraLayer() {
    if (_cameraReady && _cameraService.controller != null) {
      return FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: _cameraService.controller!.value.previewSize?.height ?? 1,
          height: _cameraService.controller!.value.previewSize?.width ?? 1,
          child: CameraPreview(_cameraService.controller!),
        ),
      );
    }
    return CameraPreviewPlaceholder(
      label: _cameraError ?? 'Say the wake word to trigger a capture.',
      accent: AppColors.voiceAccent,
    );
  }

  // ---------------- Camera controls bar ---------------- //

  Widget _cameraControlsBar() {
    if (!_cameraReady) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          _controlChip(
            icon: _cameraService.isFlashOn ? Icons.flash_on_rounded : Icons.flash_off_rounded,
            active: _cameraService.isFlashOn,
            onTap: () async {
              await _cameraService.toggleFlash();
              setState(() {});
            },
          ),
          const SizedBox(width: 8),
          _controlChip(
            icon: Icons.cameraswitch_rounded,
            onTap: () async {
              await _cameraService.switchLens();
              setState(() {});
            },
          ),
          const SizedBox(width: 8),
          _controlChip(
            icon: Icons.zoom_out_rounded,
            onTap: () async {
              await _cameraService.stepZoom(-0.5);
              setState(() {});
            },
          ),
          const SizedBox(width: 8),
          _controlChip(
            icon: Icons.zoom_in_rounded,
            onTap: () async {
              await _cameraService.stepZoom(0.5);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Widget _controlChip({required IconData icon, required VoidCallback onTap, bool active = false}) {
    return Material(
      color: active ? AppColors.voiceAccent.withValues(alpha: 0.85) : Colors.black.withValues(alpha: 0.4),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
      ),
    );
  }

  // ---------------- Status / error surfaces ---------------- //

  Widget _permissionDeniedBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Microphone permission is required for voice commands.',
              style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: openAppSettings,
              style: TextButton.styleFrom(foregroundColor: AppColors.danger, padding: EdgeInsets.zero),
              child: const Text('Open Settings'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorBanner(String message) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.danger.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.4)),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 16),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _aiStatusIndicator() {
    if (_controller.state != VoiceUiState.thinking && _controller.lastActionLabel == null) {
      return const SizedBox.shrink();
    }
    final thinking = _controller.state == VoiceUiState.thinking;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey(thinking ? 'thinking' : _controller.lastActionLabel),
        margin: const EdgeInsets.symmetric(horizontal: 20),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: (thinking ? AppColors.violet : AppColors.mint).withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (thinking)
              const Padding(
                padding: EdgeInsets.only(top: 2),
                child: SizedBox(
                  width: 12, height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.violet),
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.check_circle_rounded, color: AppColors.mint, size: 14),
              ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                thinking ? 'Asking AI to understand that…' : _controller.lastActionLabel!,
                softWrap: true,
                style: TextStyle(
                  color: thinking ? AppColors.violet : AppColors.mint,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recognizedTextCard() {
    if (_controller.recognizedText.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          '"${_controller.recognizedText}"',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _listeningIndicator() {
    final listening = _controller.state == VoiceUiState.listening;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        return SizedBox(
          width: 120,
          height: 120,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (listening)
                for (final delay in [0.0, 0.33, 0.66])
                  Builder(builder: (context) {
                    final t = (_pulse.value + delay) % 1.0;
                    return Opacity(
                      opacity: (1 - t).clamp(0, 1),
                      child: Container(
                        width: 60 + t * 60,
                        height: 60 + t * 60,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppColors.voiceAccent, width: 2),
                        ),
                      ),
                    );
                  }),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(color: AppColors.voiceAccent, shape: BoxShape.circle),
                child: Icon(
                  listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _micButton() {
    final listening = _controller.state == VoiceUiState.listening;
    return GestureDetector(
      onTap: _onMicTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
        decoration: BoxDecoration(
          color: listening ? AppColors.danger : AppColors.voiceAccent,
          borderRadius: BorderRadius.circular(30),
          boxShadow: [
            BoxShadow(
              color: (listening ? AppColors.danger : AppColors.voiceAccent).withValues(alpha: 0.4),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(listening ? Icons.stop_rounded : Icons.mic_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Text(
              listening ? 'Stop' : 'Speak a command',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
