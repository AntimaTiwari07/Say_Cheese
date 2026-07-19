import 'package:flutter/material.dart';

/// Centralized type scale. Uses the platform default font (no network
/// font fetch required) but defines consistent weights/letter-spacing
/// so the app reads as intentionally designed rather than default M3.
class AppTypography {
  AppTypography._();

  static TextTheme textTheme(Color onSurface) {
    return TextTheme(
      displayLarge: TextStyle(
        fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -0.5,
        color: onSurface, height: 1.05,
      ),
      displayMedium: TextStyle(
        fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.3,
        color: onSurface, height: 1.1,
      ),
      headlineLarge: TextStyle(
        fontSize: 28, fontWeight: FontWeight.w700, color: onSurface,
      ),
      headlineMedium: TextStyle(
        fontSize: 24, fontWeight: FontWeight.w700, color: onSurface,
      ),
      headlineSmall: TextStyle(
        fontSize: 20, fontWeight: FontWeight.w700, color: onSurface,
      ),
      titleLarge: TextStyle(
        fontSize: 18, fontWeight: FontWeight.w700, color: onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w600, color: onSurface,
      ),
      titleSmall: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w600, color: onSurface,
      ),
      bodyLarge: TextStyle(
        fontSize: 16, fontWeight: FontWeight.w400, color: onSurface, height: 1.4,
      ),
      bodyMedium: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w400, color: onSurface, height: 1.4,
      ),
      bodySmall: TextStyle(
        fontSize: 12, fontWeight: FontWeight.w400, color: onSurface, height: 1.3,
      ),
      labelLarge: TextStyle(
        fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0.2, color: onSurface,
      ),
      labelMedium: TextStyle(
        fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.2, color: onSurface,
      ),
      labelSmall: TextStyle(
        fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.3, color: onSurface,
      ),
    );
  }
}
