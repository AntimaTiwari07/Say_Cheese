import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../features/shell/main_shell.dart';
import '../../features/home/home_screen.dart';
import '../../features/gallery/gallery_screen.dart';
import '../../features/gallery/photo_detail_screen.dart';
import '../../features/settings/settings_screen.dart';
import '../../features/timer_camera/timer_camera_screen.dart';
import '../../features/pose_recommendation/pose_recommendation_screen.dart';
import '../../features/gesture_camera/gesture_camera_screen.dart';
import '../../features/smile_detection/smile_detection_screen.dart';
import '../../features/voice_capture/voice_capture_screen.dart';
import '../../features/video_recording/video_recording_screen.dart';
import '../../features/ai_enhancement/ai_enhancement_screen.dart';
import '../../models/photo_item.dart';
import 'route_names.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: RouteNames.home,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) => MainShell(navigationShell: navigationShell),
      branches: [
        StatefulShellBranch(routes: [
          GoRoute(path: RouteNames.home, builder: (context, state) => const HomeScreen()),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(
            path: RouteNames.gallery,
            builder: (context, state) => const GalleryScreen(),
            routes: [
              GoRoute(
                path: 'photo',
                builder: (context, state) => PhotoDetailScreen(item: state.extra as PhotoItem),
              ),
            ],
          ),
        ]),
        StatefulShellBranch(routes: [
          GoRoute(path: RouteNames.settings, builder: (context, state) => const SettingsScreen()),
        ]),
      ],
    ),

    // Full-screen camera experiences, pushed above the shell.
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.timerCamera,
      builder: (context, state) => const TimerCameraScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.poseRecommendation,
      builder: (context, state) => const PoseRecommendationScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.gestureCamera,
      builder: (context, state) => const GestureCameraScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.smileDetection,
      builder: (context, state) => const SmileDetectionScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.voiceCapture,
      builder: (context, state) => const VoiceCaptureScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.videoRecording,
      builder: (context, state) => const VideoRecordingScreen(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: RouteNames.aiEnhancement,
      builder: (context, state) => const AiEnhancementScreen(),
    ),
  ],
);
