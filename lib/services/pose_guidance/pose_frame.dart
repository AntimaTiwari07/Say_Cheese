// lib/services/pose_guidance/pose_frame.dart
//
// NEW FILE — part of the AI Pose Guidance module (see
// pose_guidance_controller.dart for the module overview).
//
// Pure-Dart data model for a single detected pose: no Flutter, no ML Kit
// imports. This is the shared currency between PoseDetectorService (which
// produces it), PoseComparator (which diffs two of them) and the rule
// engine (which reasons about the diff) — keeping every downstream class
// testable without a camera or a device.

/// A single landmark position, already normalized (see
/// [PoseFrame] docs) plus ML Kit's per-point detection confidence.
class LandmarkPoint {
  final double x;
  final double y;
  final double z;

  /// 0-1 detection confidence, as reported by the pose detector.
  final double visibility;

  const LandmarkPoint({
    required this.x,
    required this.y,
    this.z = 0,
    this.visibility = 1,
  });
}

/// Canonical names for MediaPipe/BlazePose's 33 pose landmarks, in their
/// standard index order. `google_mlkit_pose_detection`'s `PoseLandmarkType`
/// enum is built on the same BlazePose topology, so these names line up
/// 1:1 with `PoseLandmarkType.values` — this module only depends on the
/// string names so the comparator/rule-engine layers stay ML-Kit-free.
class PoseJoint {
  PoseJoint._();

  static const String nose = 'nose';
  static const String leftEyeInner = 'leftEyeInner';
  static const String leftEye = 'leftEye';
  static const String leftEyeOuter = 'leftEyeOuter';
  static const String rightEyeInner = 'rightEyeInner';
  static const String rightEye = 'rightEye';
  static const String rightEyeOuter = 'rightEyeOuter';
  static const String leftEar = 'leftEar';
  static const String rightEar = 'rightEar';
  static const String leftMouth = 'leftMouth';
  static const String rightMouth = 'rightMouth';
  static const String leftShoulder = 'leftShoulder';
  static const String rightShoulder = 'rightShoulder';
  static const String leftElbow = 'leftElbow';
  static const String rightElbow = 'rightElbow';
  static const String leftWrist = 'leftWrist';
  static const String rightWrist = 'rightWrist';
  static const String leftPinky = 'leftPinky';
  static const String rightPinky = 'rightPinky';
  static const String leftIndex = 'leftIndex';
  static const String rightIndex = 'rightIndex';
  static const String leftThumb = 'leftThumb';
  static const String rightThumb = 'rightThumb';
  static const String leftHip = 'leftHip';
  static const String rightHip = 'rightHip';
  static const String leftKnee = 'leftKnee';
  static const String rightKnee = 'rightKnee';
  static const String leftAnkle = 'leftAnkle';
  static const String rightAnkle = 'rightAnkle';
  static const String leftHeel = 'leftHeel';
  static const String rightHeel = 'rightHeel';
  static const String leftFootIndex = 'leftFootIndex';
  static const String rightFootIndex = 'rightFootIndex';

  /// All 33 joints, in MediaPipe's canonical order.
  static const List<String> all = [
    nose,
    leftEyeInner, leftEye, leftEyeOuter,
    rightEyeInner, rightEye, rightEyeOuter,
    leftEar, rightEar,
    leftMouth, rightMouth,
    leftShoulder, rightShoulder,
    leftElbow, rightElbow,
    leftWrist, rightWrist,
    leftPinky, rightPinky,
    leftIndex, rightIndex,
    leftThumb, rightThumb,
    leftHip, rightHip,
    leftKnee, rightKnee,
    leftAnkle, rightAnkle,
    leftHeel, rightHeel,
    leftFootIndex, rightFootIndex,
  ];
}

/// The named joint-angle triples this module scores. Angles are far more
/// pose-invariant than raw positions (independent of the subject's
/// distance from the camera or minor framing offsets), so they carry most
/// of the similarity weight — see [SimilarityCalculator].
class AngleJoint {
  AngleJoint._();
  static const String leftElbow = 'leftElbow';
  static const String rightElbow = 'rightElbow';
  static const String leftShoulder = 'leftShoulder';
  static const String rightShoulder = 'rightShoulder';
  static const String leftHip = 'leftHip';
  static const String rightHip = 'rightHip';
  static const String leftKnee = 'leftKnee';
  static const String rightKnee = 'rightKnee';
}

/// One fully-processed pose sample: all detected landmarks, normalized to
/// be independent of the subject's position/size in frame (hip-centered,
/// shoulder-width scaled — same convention as `PoseService._normalizePose`
/// elsewhere in this app, so both pose pipelines reason about coordinates
/// the same way), plus the derived joint angles.
class PoseFrame {
  final Map<String, LandmarkPoint> landmarks;
  final Map<String, double> angles;
  final DateTime capturedAt;

  /// Shoulder span as a fraction of the source image's width, measured
  /// *before* normalization — a rough, free-from-the-same-landmarks proxy
  /// for "how close the subject is to the camera" (same idea as
  /// `PoseService._estimateBodyProximity`). Null if the source image's
  /// width wasn't available. Used only for the "move closer/farther"
  /// guidance rules, never for the similarity score itself.
  final double? proximity;

  PoseFrame({
    required this.landmarks,
    required this.angles,
    this.proximity,
    DateTime? capturedAt,
  }) : capturedAt = capturedAt ?? DateTime.now();

  bool get isEmpty => landmarks.isEmpty;

  LandmarkPoint? operator [](String joint) => landmarks[joint];

  /// Mean per-landmark detection confidence (0-1) across every landmark
  /// this frame has. Used by the rule engine as a cheap, honest signal for
  /// "can I trust this frame enough to give a specific correction, or
  /// should I just ask the user to move closer" — see
  /// `RuleEngine._lowConfidenceThreshold`.
  double get averageVisibility {
    if (landmarks.isEmpty) return 0;
    var sum = 0.0;
    for (final point in landmarks.values) {
      sum += point.visibility;
    }
    return sum / landmarks.length;
  }
}
