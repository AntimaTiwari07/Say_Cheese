import 'package:flutter/material.dart';
import '../core/theme/app_colors.dart';

enum CaptureModeId {
  timerCamera,
  poseRecommendation,
  gestureCamera,
  smileDetection,
  voiceCapture,
  videoRecording,
  aiEnhancement,
}

class CaptureMode {
  final CaptureModeId id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String route;
  final bool isLive; // whether backend integration is connected yet

  const CaptureMode({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.route,
    this.isLive = false,
  });
}

/// Static registry describing every capture mode on the Home grid.
/// `isLive` flips to true as each backend integration step is completed.
class CaptureModes {
  CaptureModes._();

  static const List<CaptureMode> all = [
    CaptureMode(
      id: CaptureModeId.timerCamera,
      title: 'Timer Camera',
      subtitle: 'Countdown & auto-capture',
      icon: Icons.timer_outlined,
      accent: AppColors.timerAccent,
      route: '/timer-camera',
      isLive: true, // Step 1 — real device camera capture
    ),
    CaptureMode(
      id: CaptureModeId.poseRecommendation,
      title: 'Pose Guide',
      subtitle: 'Match a reference pose',
      icon: Icons.accessibility_new_rounded,
      accent: AppColors.poseAccent,
      route: '/pose-recommendation',
      isLive: true, // Step 2 — on-device pose/face similarity scoring
    ),
    CaptureMode(
      id: CaptureModeId.gestureCamera,
      title: 'Gesture Camera',
      subtitle: 'Hands-free hand gestures',
      icon: Icons.front_hand_outlined,
      accent: AppColors.gestureAccent,
      route: '/gesture-camera',
      isLive: true, // Step 3 — native MediaPipe gesture recognition
    ),
    CaptureMode(
      id: CaptureModeId.smileDetection,
      title: 'Smile Capture',
      subtitle: 'Auto-shoot on smile',
      icon: Icons.emoji_emotions_outlined,
      accent: AppColors.smileAccent,
      route: '/smile-detection',
      isLive: true, // Step 4 — on-device smile classification
    ),
    CaptureMode(
      id: CaptureModeId.voiceCapture,
      title: 'Voice Capture',
      subtitle: 'Say "cheese" to shoot',
      icon: Icons.mic_none_rounded,
      accent: AppColors.voiceAccent,
      route: '/voice-capture',
      isLive: true, // Step 5 — on-device speech recognition + Groq NLU fallback
    ),
    CaptureMode(
      id: CaptureModeId.videoRecording,
      title: 'Video',
      subtitle: 'Record with gesture control',
      icon: Icons.videocam_outlined,
      accent: AppColors.videoAccent,
      route: '/video-recording',
      isLive: true, // Step 8 — real device video recording
    ),
    CaptureMode(
      id: CaptureModeId.aiEnhancement,
      title: 'AI Enhance',
      subtitle: 'Face restoration & retouch',
      icon: Icons.auto_fix_high_rounded,
      accent: AppColors.enhanceAccent,
      route: '/ai-enhancement',
    ),
  ];
}
