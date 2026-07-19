// lib/services/pose_guidance/pose_detector_service.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Thin wrapper around google_mlkit_pose_detection responsible for exactly
// one thing: turning a reference image file or a live CameraImage into a
// normalized PoseFrame of all 33 landmarks. Uses its OWN PoseDetector
// instances, entirely separate from the ones already owned by
// PoseService (services/pose_service.dart) — the existing Pose
// Recommendation matching pipeline keeps working completely unchanged
// whether or not AI Guidance is active.
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'pose_frame.dart';
import '../ml_kit_image_utils.dart';

/// Maps every `PoseLandmarkType` to our string-keyed [PoseJoint] name so
/// the rest of this module never has to import google_mlkit_pose_detection.
const Map<PoseLandmarkType, String> _kJointNames = {
  PoseLandmarkType.nose: PoseJoint.nose,
  PoseLandmarkType.leftEyeInner: PoseJoint.leftEyeInner,
  PoseLandmarkType.leftEye: PoseJoint.leftEye,
  PoseLandmarkType.leftEyeOuter: PoseJoint.leftEyeOuter,
  PoseLandmarkType.rightEyeInner: PoseJoint.rightEyeInner,
  PoseLandmarkType.rightEye: PoseJoint.rightEye,
  PoseLandmarkType.rightEyeOuter: PoseJoint.rightEyeOuter,
  PoseLandmarkType.leftEar: PoseJoint.leftEar,
  PoseLandmarkType.rightEar: PoseJoint.rightEar,
  PoseLandmarkType.leftMouth: PoseJoint.leftMouth,
  PoseLandmarkType.rightMouth: PoseJoint.rightMouth,
  PoseLandmarkType.leftShoulder: PoseJoint.leftShoulder,
  PoseLandmarkType.rightShoulder: PoseJoint.rightShoulder,
  PoseLandmarkType.leftElbow: PoseJoint.leftElbow,
  PoseLandmarkType.rightElbow: PoseJoint.rightElbow,
  PoseLandmarkType.leftWrist: PoseJoint.leftWrist,
  PoseLandmarkType.rightWrist: PoseJoint.rightWrist,
  PoseLandmarkType.leftPinky: PoseJoint.leftPinky,
  PoseLandmarkType.rightPinky: PoseJoint.rightPinky,
  PoseLandmarkType.leftIndex: PoseJoint.leftIndex,
  PoseLandmarkType.rightIndex: PoseJoint.rightIndex,
  PoseLandmarkType.leftThumb: PoseJoint.leftThumb,
  PoseLandmarkType.rightThumb: PoseJoint.rightThumb,
  PoseLandmarkType.leftHip: PoseJoint.leftHip,
  PoseLandmarkType.rightHip: PoseJoint.rightHip,
  PoseLandmarkType.leftKnee: PoseJoint.leftKnee,
  PoseLandmarkType.rightKnee: PoseJoint.rightKnee,
  PoseLandmarkType.leftAnkle: PoseJoint.leftAnkle,
  PoseLandmarkType.rightAnkle: PoseJoint.rightAnkle,
  PoseLandmarkType.leftHeel: PoseJoint.leftHeel,
  PoseLandmarkType.rightHeel: PoseJoint.rightHeel,
  PoseLandmarkType.leftFootIndex: PoseJoint.leftFootIndex,
  PoseLandmarkType.rightFootIndex: PoseJoint.rightFootIndex,
};

class PoseDetectorService {
  PoseDetectorService();

  final PoseDetector _streamDetector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
  );
  final PoseDetector _singleImageDetector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.single),
  );

  /// Extracts a normalized [PoseFrame] (all 33 landmarks) from a
  /// user-picked reference photo. Returns null if no person/pose could be
  /// detected in the image.
  Future<PoseFrame?> detectFromImageFile(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final poses = await _singleImageDetector.processImage(inputImage);
    if (poses.isEmpty) return null;
    final imageWidth = await _decodeImageWidth(imagePath);
    return _toPoseFrame(poses.first, imageWidth: imageWidth);
  }

  /// Extracts a normalized [PoseFrame] from one live camera frame. Returns
  /// null if nothing was detected or the frame format isn't one ML Kit can
  /// consume — callers should keep showing the previous guidance rather
  /// than treating this as "no match".
  Future<PoseFrame?> detectFromCameraImage(
    CameraImage image,
    int sensorOrientation, {
    CameraLensDirection? lensDirection,
  }) async {
    final inputImage = inputImageFromCameraImage(image, sensorOrientation, lensDirection: lensDirection);
    if (inputImage == null) return null;
    final poses = await _streamDetector.processImage(inputImage);
    if (poses.isEmpty) return null;
    return _toPoseFrame(poses.first, imageWidth: image.width.toDouble());
  }

  /// One-off decode used only when loading a reference photo (never on the
  /// per-frame live path), purely to get pixel width for the proximity
  /// heuristic.
  Future<double?> _decodeImageWidth(String imagePath) async {
    try {
      final bytes = await File(imagePath).readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width.toDouble();
      frame.image.dispose();
      return width;
    } catch (_) {
      return null;
    }
  }

  PoseFrame? _toPoseFrame(Pose pose, {double? imageWidth}) {
    final raw = <String, LandmarkPoint>{};
    for (final entry in _kJointNames.entries) {
      final lm = pose.landmarks[entry.key];
      if (lm == null) continue;
      raw[entry.value] = LandmarkPoint(x: lm.x, y: lm.y, z: lm.z, visibility: lm.likelihood);
    }
    // Need at least the hips + shoulders to normalize/derive anything
    // meaningful — otherwise skip this frame entirely.
    if (raw[PoseJoint.leftHip] == null ||
        raw[PoseJoint.rightHip] == null ||
        raw[PoseJoint.leftShoulder] == null ||
        raw[PoseJoint.rightShoulder] == null) {
      return null;
    }

    double? proximity;
    if (imageWidth != null && imageWidth > 0) {
      final left = raw[PoseJoint.leftShoulder]!;
      final right = raw[PoseJoint.rightShoulder]!;
      final shoulderWidthPx = sqrt(pow(left.x - right.x, 2) + pow(left.y - right.y, 2));
      proximity = (shoulderWidthPx / imageWidth).clamp(0.0, 1.0);
    }

    final normalized = _normalize(raw);
    final angles = _extractAngles(normalized);
    return PoseFrame(landmarks: normalized, angles: angles, proximity: proximity);
  }

  /// Hip-center + shoulder-width normalization — same convention as
  /// `PoseService._normalizePose` so both pose pipelines in this app agree
  /// on what "normalized coordinates" means.
  Map<String, LandmarkPoint> _normalize(Map<String, LandmarkPoint> landmarks) {
    final leftHip = landmarks[PoseJoint.leftHip]!;
    final rightHip = landmarks[PoseJoint.rightHip]!;
    final centerX = (leftHip.x + rightHip.x) / 2;
    final centerY = (leftHip.y + rightHip.y) / 2;

    final leftShoulder = landmarks[PoseJoint.leftShoulder]!;
    final rightShoulder = landmarks[PoseJoint.rightShoulder]!;
    var shoulderWidth = sqrt(
      pow(leftShoulder.x - rightShoulder.x, 2) + pow(leftShoulder.y - rightShoulder.y, 2),
    );
    if (shoulderWidth < 1e-6) shoulderWidth = 1;

    final normalized = <String, LandmarkPoint>{};
    landmarks.forEach((joint, point) {
      normalized[joint] = LandmarkPoint(
        x: (point.x - centerX) / shoulderWidth,
        y: (point.y - centerY) / shoulderWidth,
        z: point.z / shoulderWidth,
        visibility: point.visibility,
      );
    });
    return normalized;
  }

  double _angle(LandmarkPoint a, LandmarkPoint b, LandmarkPoint c) {
    final baX = a.x - b.x, baY = a.y - b.y;
    final bcX = c.x - b.x, bcY = c.y - b.y;
    final dot = baX * bcX + baY * bcY;
    final magBa = sqrt(baX * baX + baY * baY);
    final magBc = sqrt(bcX * bcX + bcY * bcY);
    if (magBa == 0 || magBc == 0) return 0;
    var cosine = (dot / (magBa * magBc)).clamp(-1.0, 1.0);
    return acos(cosine) * 180 / pi;
  }

  Map<String, double> _extractAngles(Map<String, LandmarkPoint> lm) {
    final angles = <String, double>{};
    void tryAngle(String name, String a, String b, String c) {
      final pa = lm[a], pb = lm[b], pc = lm[c];
      if (pa != null && pb != null && pc != null) {
        angles[name] = _angle(pa, pb, pc);
      }
    }

    tryAngle(AngleJoint.leftElbow, PoseJoint.leftShoulder, PoseJoint.leftElbow, PoseJoint.leftWrist);
    tryAngle(AngleJoint.rightElbow, PoseJoint.rightShoulder, PoseJoint.rightElbow, PoseJoint.rightWrist);
    tryAngle(AngleJoint.leftShoulder, PoseJoint.leftElbow, PoseJoint.leftShoulder, PoseJoint.leftHip);
    tryAngle(AngleJoint.rightShoulder, PoseJoint.rightElbow, PoseJoint.rightShoulder, PoseJoint.rightHip);
    tryAngle(AngleJoint.leftKnee, PoseJoint.leftHip, PoseJoint.leftKnee, PoseJoint.leftAnkle);
    tryAngle(AngleJoint.rightKnee, PoseJoint.rightHip, PoseJoint.rightKnee, PoseJoint.rightAnkle);
    tryAngle(AngleJoint.leftHip, PoseJoint.leftShoulder, PoseJoint.leftHip, PoseJoint.leftKnee);
    tryAngle(AngleJoint.rightHip, PoseJoint.rightShoulder, PoseJoint.rightHip, PoseJoint.rightKnee);
    return angles;
  }

  Future<void> dispose() async {
    await _streamDetector.close();
    await _singleImageDetector.close();
  }
}
