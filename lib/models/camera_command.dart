// lib/models/camera_command.dart
//
// NEW FILE. The structured command contract everything targets:
// the offline VoiceCommandParser produces these directly; GroqService
// parses the LLM's JSON into these. The camera is only ever driven
// through this typed model — never by raw strings.
enum CameraActionType {
  capturePhoto,
  startVideo,
  stopVideo,
  flashOn,
  flashOff,
  switchCamera,
  zoomIn,
  zoomOut,
  // Navigation — "open <mode>" / "go to <mode>".
  openHome,
  openTimerCamera,
  openGestureCamera,
  openPoseRecommendation,
  openSmileDetection,
  openVoiceCapture,
  openVideoRecording,
  openGallery,
  openSettings,
  // Content request, not a device action — answered with text, not executed.
  suggestPoses,
  unknown,
}

class CameraCommand {
  final CameraActionType action;
  final int? delaySeconds; // capture_photo — self-timer before the (first) shot
  final int? durationSeconds; // start_video
  final String? cameraLens; // "front" | "back"
  /// Number of photos requested, e.g. "click my 5 photos" -> 5. Null/1 means
  /// a single capture — callers should treat null as 1, not "unknown".
  final int? count;
  /// Gap between consecutive shots in a multi-photo capture sequence.
  /// Null means "use the caller's default burst interval".
  final int? intervalSeconds;
  /// How confident the parser is that this is the right command, 0.0-1.0.
  /// The offline keyword parser sets this from match specificity; commands
  /// built from the Groq NLU fallback default to a fixed high confidence
  /// since the LLM already did the disambiguation.
  final double confidence;

  const CameraCommand({
    required this.action,
    this.delaySeconds,
    this.durationSeconds,
    this.cameraLens,
    this.count,
    this.intervalSeconds,
    this.confidence = 1.0,
  });

  /// Photo count clamped to a sane range so a misheard/garbled number (or a
  /// prank "take a thousand photos") can never wedge the camera in a huge
  /// runaway sequence. Always >= 1.
  int get resolvedCount => (count ?? 1).clamp(1, 50);

  /// Parses the JSON shape the system prompt asks the LLM for, e.g.
  /// {"action": "capture_photo", "delay": 5, "camera": "front", "count": 5}
  factory CameraCommand.fromJson(Map<String, dynamic> json) {
    return CameraCommand(
      action: _actionFromString(json['action'] as String?),
      delaySeconds: _asInt(json['delay']),
      durationSeconds: _asInt(json['duration']),
      cameraLens: json['camera'] as String?,
      count: _asInt(json['count']) ?? _asInt(json['quantity']),
      intervalSeconds: _asInt(json['interval']),
      // The LLM already resolved ambiguity by the time it returns JSON, so
      // treat its output as high-confidence rather than re-guessing here.
      confidence: 0.9,
    );
  }

  static int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static CameraActionType _actionFromString(String? raw) {
    switch (raw) {
      case 'capture_photo':
        return CameraActionType.capturePhoto;
      case 'start_video':
        return CameraActionType.startVideo;
      case 'stop_video':
        return CameraActionType.stopVideo;
      case 'flash_on':
        return CameraActionType.flashOn;
      case 'flash_off':
        return CameraActionType.flashOff;
      case 'switch_camera':
        return CameraActionType.switchCamera;
      case 'zoom_in':
        return CameraActionType.zoomIn;
      case 'zoom_out':
        return CameraActionType.zoomOut;
      case 'open_home':
        return CameraActionType.openHome;
      case 'open_timer_camera':
        return CameraActionType.openTimerCamera;
      case 'open_gesture_camera':
        return CameraActionType.openGestureCamera;
      case 'open_pose_recommendation':
        return CameraActionType.openPoseRecommendation;
      case 'open_smile_detection':
        return CameraActionType.openSmileDetection;
      case 'open_voice_capture':
        return CameraActionType.openVoiceCapture;
      case 'open_video_recording':
        return CameraActionType.openVideoRecording;
      case 'open_gallery':
        return CameraActionType.openGallery;
      case 'open_settings':
        return CameraActionType.openSettings;
      case 'suggest_poses':
        return CameraActionType.suggestPoses;
      default:
        return CameraActionType.unknown;
    }
  }
}
