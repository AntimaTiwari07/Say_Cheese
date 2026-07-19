import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// Small pill shown on feature screens to make it obvious whether we're
/// looking at a UI preview or a live backend-connected feed.
class StatusBanner extends StatelessWidget {
  final bool isLive;
  final String previewLabel;
  final String liveLabel;

  const StatusBanner({
    super.key,
    required this.isLive,
    this.previewLabel = 'Preview mode — backend not connected',
    this.liveLabel = 'Live — connected to detection backend',
  });

  @override
  Widget build(BuildContext context) {
    final color = isLive ? AppColors.mint : AppColors.warning;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            isLive ? liveLabel : previewLabel,
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
