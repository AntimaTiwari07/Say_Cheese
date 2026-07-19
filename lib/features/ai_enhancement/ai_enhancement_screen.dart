import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/status_banner.dart';
import '../../state/connection_provider.dart';
import '../../state/gallery_provider.dart';

class AiEnhancementScreen extends StatefulWidget {
  const AiEnhancementScreen({super.key});

  @override
  State<AiEnhancementScreen> createState() => _AiEnhancementScreenState();
}

class _AiEnhancementScreenState extends State<AiEnhancementScreen> {
  double _reveal = 0.5;
  bool _enhancing = false;
  bool _enhanced = false;

  Future<void> _enhance() async {
    setState(() => _enhancing = true);
    // TODO(integration - Step 7): POST the selected image to the backend's
    // GFPGAN `enhance_image()` endpoint and replace the "after" preview
    // with the returned `_enhanced` file.
    await Future.delayed(const Duration(seconds: 2));
    if (!mounted) return;
    setState(() {
      _enhancing = false;
      _enhanced = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isLive = context.watch<ConnectionProvider>().isConnected;
    final last = context.watch<GalleryProvider>().lastCaptured;

    return Scaffold(
      appBar: AppBar(title: const Text('AI Enhance')),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatusBanner(isLive: isLive),
            const SizedBox(height: 16),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: AppColors.charcoal,
                  borderRadius: BorderRadius.circular(24),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const _MockPortrait(sharp: false),
                    ClipRect(
                      clipper: _RevealClipper(_reveal),
                      child: const _MockPortrait(sharp: true),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 16,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: AppColors.enhanceAccent,
                            thumbColor: AppColors.enhanceAccent,
                          ),
                          child: Slider(
                            value: _reveal,
                            onChanged: (v) => setState(() => _reveal = v),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 14,
                      left: 14,
                      child: _tag('Original'),
                    ),
                    Positioned(
                      top: 14,
                      right: 14,
                      child: _tag(_enhanced ? 'Enhanced' : 'Preview'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              last == null
                  ? 'No recent capture found — take a photo first.'
                  : 'Enhancing: ${last.sourceMode ?? "Last capture"}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: const Color(0xFF9A9AA6)),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _enhancing ? null : _enhance,
              icon: _enhancing
                  ? const SizedBox(
                      width: 18, height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.auto_fix_high_rounded),
              label: Text(_enhancing ? 'Restoring face detail…' : 'Run AI Enhancement'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.enhanceAccent),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _tag(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

class _MockPortrait extends StatelessWidget {
  final bool sharp;
  const _MockPortrait({required this.sharp});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: sharp
              ? [AppColors.enhanceAccent.withValues(alpha: 0.5), AppColors.ink]
              : [AppColors.slate, AppColors.ink],
        ),
      ),
      child: Center(
        child: Icon(
          Icons.face_retouching_natural_rounded,
          size: 80,
          color: sharp ? Colors.white70 : Colors.white24,
        ),
      ),
    );
  }
}

class _RevealClipper extends CustomClipper<Rect> {
  final double reveal;
  _RevealClipper(this.reveal);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * reveal, size.height);

  @override
  bool shouldReclip(covariant _RevealClipper oldClipper) => oldClipper.reveal != reveal;
}
