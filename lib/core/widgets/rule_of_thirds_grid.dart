import 'package:flutter/material.dart';

/// A subtle rule-of-thirds compositional grid drawn over the camera
/// preview. Purely decorative — callers should wrap it in [IgnorePointer]
/// so it never intercepts touches. Works the same whether it's layered
/// over the live preview alone, the small corner pose card, the full-screen
/// pose card, or Shadow Overlay mode, since it just paints two evenly
/// spaced horizontal and vertical lines across whatever space it's given.
class RuleOfThirdsGrid extends StatelessWidget {
  const RuleOfThirdsGrid({
    super.key,
    this.color = Colors.white,
    this.strokeWidth = 1,
  });

  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _RuleOfThirdsPainter(color: color, strokeWidth: strokeWidth),
      size: Size.infinite,
    );
  }
}

class _RuleOfThirdsPainter extends CustomPainter {
  _RuleOfThirdsPainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.55)
      ..strokeWidth = strokeWidth;

    final x1 = size.width / 3;
    final x2 = size.width * 2 / 3;
    final y1 = size.height / 3;
    final y2 = size.height * 2 / 3;

    canvas.drawLine(Offset(x1, 0), Offset(x1, size.height), paint);
    canvas.drawLine(Offset(x2, 0), Offset(x2, size.height), paint);
    canvas.drawLine(Offset(0, y1), Offset(size.width, y1), paint);
    canvas.drawLine(Offset(0, y2), Offset(size.width, y2), paint);
  }

  @override
  bool shouldRepaint(covariant _RuleOfThirdsPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
  }
}
