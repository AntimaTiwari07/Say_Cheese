import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Fills the camera viewport until the real `camera` package feed (or a
/// frame streamed from the Python backend) is wired in during the
/// feature-by-feature integration steps.
class CameraPreviewPlaceholder extends StatelessWidget {
  final String label;
  final Color accent;
  final Widget? overlay;

  const CameraPreviewPlaceholder({
    super.key,
    required this.label,
    required this.accent,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                AppColors.slate.withValues(alpha: 0.9),
                AppColors.ink,
              ],
            ),
          ),
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withValues(alpha: 0.14),
                ),
                child: Icon(Icons.videocam_off_rounded, color: accent, size: 32),
              ),
              const SizedBox(height: 14),
              Text(
                label,
                style: const TextStyle(color: Color(0xFF9A9AA6), fontSize: 13),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        if (overlay != null) overlay!,
      ],
    );
  }
}
