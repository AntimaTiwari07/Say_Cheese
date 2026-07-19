// lib/features/pose_recommendation/widgets/ai_guidance_overlay.dart
//
// NEW FILE. Pure presentation for PoseGuidanceController — a compact
// score ring plus the single highest-priority guidance message, updating
// only when the message actually changes (AnimatedSwitcher keyed by
// message id) so it never flickers frame-to-frame. Purely additive UI:
// only ever mounted when the user has switched AI Pose Guidance on.
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../services/pose_guidance/pose_guidance_controller.dart';

class AiGuidanceOverlay extends StatelessWidget {
  final PoseGuidanceController controller;
  final VoidCallback onCaptureNow;

  const AiGuidanceOverlay({
    super.key,
    required this.controller,
    required this.onCaptureNow,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final score = controller.similarity;
        final guidance = controller.guidance;
        final scoreColor = score >= 85
            ? AppColors.mint
            : score >= 60
                ? AppColors.warning
                : AppColors.danger;

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.poseAccent.withValues(alpha: 0.6)),
          ),
          child: Row(
            children: [
              _ScoreRing(score: score, color: scoreColor),
              const SizedBox(width: 12),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    guidance?.displayText ?? 'Finding your pose…',
                    // Keying on the message id (not the possibly-rewritten
                    // text) is what satisfies "update only when it
                    // changes" — a Groq rewrite of the SAME message
                    // crossfades in-place instead of re-triggering as a
                    // brand-new message.
                    key: ValueKey(guidance?.message.id ?? 'searching'),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Material(
                color: AppColors.poseAccent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onCaptureNow,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Text(
                      'Capture',
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The controller only pushes a new [score] a few times a second (see
/// PoseGuidanceController's UI-update throttle), which is deliberate — but
/// tweening between those steps, instead of jumping straight to each new
/// value, is what makes the ring read as smooth motion rather than a
/// series of little snaps. Explicitly stateful (rather than a
/// [TweenAnimationBuilder] with an unset `begin`) so the animation's
/// starting point is always an exact, known value: the score this ring
/// was actually showing a moment ago.
class _ScoreRing extends StatefulWidget {
  final double score;
  final Color color;
  const _ScoreRing({required this.score, required this.color});

  @override
  State<_ScoreRing> createState() => _ScoreRingState();
}

class _ScoreRingState extends State<_ScoreRing> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late Animation<double> _animation = _buildAnimation(widget.score, widget.score);

  Animation<double> _buildAnimation(double from, double to) {
    return Tween<double>(begin: from, end: to)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
  }

  @override
  void didUpdateWidget(_ScoreRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.score != widget.score) {
      _animation = _buildAnimation(_animation.value, widget.score);
      _controller
        ..value = 0.0
        ..forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 40,
      height: 40,
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, _) {
          final animatedScore = _animation.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: (animatedScore / 100).clamp(0.0, 1.0),
                strokeWidth: 4,
                backgroundColor: Colors.white24,
                valueColor: AlwaysStoppedAnimation(widget.color),
              ),
              Text(
                '${animatedScore.round()}',
                style: TextStyle(color: widget.color, fontWeight: FontWeight.w800, fontSize: 11),
              ),
            ],
          );
        },
      ),
    );
  }
}
