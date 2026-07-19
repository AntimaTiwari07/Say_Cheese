import 'package:flutter/material.dart';

/// Say Cheese brand palette.
///
/// Warm coral as the primary "shutter" accent, deep charcoal/ink surfaces
/// for a camera-app feel, and a soft cream for light-mode surfaces.
class AppColors {
  AppColors._();

  // Brand seed
  static const Color coral = Color(0xFFFF6B5B);
  static const Color coralDark = Color(0xFFE04F40);
  static const Color sunflower = Color(0xFFFFC857);
  static const Color mint = Color(0xFF3DDC97);
  static const Color sky = Color(0xFF4CC9F0);
  static const Color violet = Color(0xFF9D6BFF);

  // Neutrals
  static const Color ink = Color(0xFF14141A);
  static const Color charcoal = Color(0xFF1E1E26);
  static const Color slate = Color(0xFF2B2B35);
  static const Color cream = Color(0xFFFFF9F4);
  static const Color fog = Color(0xFFF1EEE9);

  // Semantic
  static const Color success = mint;
  static const Color warning = sunflower;
  static const Color danger = Color(0xFFFF4D4D);

  // Per-mode accent colors, used for ModeCards + feature theming
  static const Color timerAccent = coral;
  static const Color poseAccent = violet;
  static const Color gestureAccent = sky;
  static const Color smileAccent = sunflower;
  static const Color voiceAccent = mint;
  static const Color galleryAccent = Color(0xFFFF8FB1);
  static const Color enhanceAccent = Color(0xFF7C83FD);
  static const Color videoAccent = Color(0xFFFF5D8F);
  static const Color settingsAccent = Color(0xFF9AA5B1);

  static const List<Color> shutterGradient = [coral, sunflower];
}
