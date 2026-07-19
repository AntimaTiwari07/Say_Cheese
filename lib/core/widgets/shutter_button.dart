import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// The primary capture control, placed at the bottom-center of every
/// camera screen so it's reachable with a thumb in one-handed use.
class ShutterButton extends StatefulWidget {
  final VoidCallback onTap;
  final bool isBusy;
  final bool isRecording;
  final double size;

  const ShutterButton({
    super.key,
    required this.onTap,
    this.isBusy = false,
    this.isRecording = false,
    this.size = 78,
  });

  @override
  State<ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends State<ShutterButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.isRecording ? AppColors.danger : Colors.white;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapCancel: () => setState(() => _pressed = false),
      onTapUp: (_) => setState(() => _pressed = false),
      onTap: widget.isBusy ? null : widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: widget.size,
          height: widget.size,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 3.5),
          ),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            decoration: BoxDecoration(
              color: color,
              shape: widget.isRecording ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: widget.isRecording ? BorderRadius.circular(10) : null,
            ),
            child: widget.isBusy
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      valueColor: AlwaysStoppedAnimation(AppColors.ink),
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
