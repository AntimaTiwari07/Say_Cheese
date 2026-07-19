// lib/services/pose_service.dart
//
// NEW FILE. On-device pose/selfie matching against a bundled reference
// JSON (produced offline by your existing Python pose/extractor.py
// pipeline — see assets/pose_data/*.json).
//
// - UPPER_BODY / FULL_BODY references: ports pose/body_extractor.py's
//   normalize_pose()/extract_angles() and pose/pose_matcher.py's
//   landmark_similarity()/angle_similarity() (weights 0.2 / 0.8) using
//   google_mlkit_pose_detection.
// - SELFIE references: approximates pose/face_extractor.py's rotation
//   scoring using google_mlkit_face_detection's head Euler angles
//   (mlkit gives these directly, so no manual roll/pitch/yaw math is
//   needed the way face_extractor.py does it). Hand-similarity from
//   selfie_matcher.py is NOT ported — ML Kit has no on-device hand
//   landmark detector, so selfie scoring here is face-only.
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show Size;
import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'ml_kit_image_utils.dart';

class PoseMatchResult {
  final double finalScore; // 0-100, same scale as your Python final_score

  /// Heuristic "how much of the frame the subject fills", roughly 0-1.
  /// Derived for free from the same ML Kit landmarks used for scoring —
  /// shoulder span (body references) or face width (selfie references)
  /// as a fraction of the analyzed frame's width. Null if it couldn't be
  /// computed for this frame (e.g. shoulders out of view). Used by the
  /// Pose Recommendation screen to estimate camera distance without any
  /// extra AI model.
  final double? proximity;

  const PoseMatchResult(this.finalScore, {this.proximity});
}

/// Coarse camera-distance classification derived from [PoseMatchResult.proximity].
enum PoseDistanceZone { unknown, far, close }

class PoseService {
  PoseService._();
  static final PoseService instance = PoseService._();

  final PoseDetector _poseDetector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
  );
  final FaceDetector _faceDetector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      enableClassification: false,
    ),
  );

  // Single-image detectors used only for extracting a reference from a
  // user-picked photo (Pose Recommendation upload flow) — kept separate
  // from the stream detectors above so live frame analysis is unaffected.
  final PoseDetector _referencePoseDetector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.single),
  );
  final FaceDetector _referenceFaceDetector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.accurate,
      enableClassification: false,
    ),
  );

  Map<String, dynamic>? _reference;
  String? _referenceAssetPath;

  // ---------------- Distance estimation (no extra AI model) ---------------- //
  //
  // Reuses the landmarks already produced for pose/face scoring: subject
  // fills more of the frame the closer they stand. Two thresholds with a
  // hysteresis band between them stop the far/close call from flickering
  // when the subject is hovering right around the boundary.
  static const double _farProximityThreshold = 0.20;
  static const double _closeProximityThreshold = 0.30;

  /// Classifies [proximity] (0-1 "fraction of frame width filled") into a
  /// [PoseDistanceZone], keeping the [previous] zone while proximity sits
  /// inside the hysteresis band so the UI doesn't flicker between modes.
  static PoseDistanceZone classifyDistance(double proximity, PoseDistanceZone previous) {
    if (proximity < _farProximityThreshold) return PoseDistanceZone.far;
    if (proximity > _closeProximityThreshold) return PoseDistanceZone.close;
    if (previous == PoseDistanceZone.unknown) {
      final midpoint = (_farProximityThreshold + _closeProximityThreshold) / 2;
      return proximity < midpoint ? PoseDistanceZone.far : PoseDistanceZone.close;
    }
    return previous;
  }

  Future<void> loadReference(String assetPath) async {
    if (_referenceAssetPath == assetPath && _reference != null) return;
    final raw = await rootBundle.loadString(assetPath);
    _reference = jsonDecode(raw) as Map<String, dynamic>;
    _referenceAssetPath = assetPath;
  }

  /// Builds a reference directly from a user-uploaded reference photo
  /// (Pose Recommendation's Gallery/Google Photos upload flow), instead of
  /// a bundled JSON asset. Tries full/upper-body pose landmarks first,
  /// then falls back to a face-only (selfie-style) reference. Returns
  /// false — and clears any previous reference — if neither could be
  /// detected in the photo, so scoring degrades to 0 rather than
  /// comparing against stale data from a different pose.
  Future<bool> loadReferenceFromImageFile(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);

    try {
      final poses = await _referencePoseDetector.processImage(inputImage);
      if (poses.isNotEmpty) {
        final raw = <String, Map<String, double>>{};
        var complete = true;
        for (final entry in _importantLandmarks.entries) {
          final lm = poses.first.landmarks[entry.value];
          if (lm == null) {
            complete = false;
            break;
          }
          raw[entry.key] = {'x': lm.x, 'y': lm.y, 'visibility': lm.likelihood};
        }
        if (complete) {
          final normalized = _normalizePose(raw);
          _reference = {
            'image_type': 'BODY',
            'body': {
              'landmarks': normalized,
              'angles': _extractAngles(normalized),
            },
          };
          _referenceAssetPath = imagePath;
          return true;
        }
      }
    } catch (_) {
      // Fall through to the face-only attempt below.
    }

    try {
      final faces = await _referenceFaceDetector.processImage(inputImage);
      if (faces.isNotEmpty) {
        final face = faces.first;
        _reference = {
          'image_type': 'SELFIE',
          'face': {
            'rotation': {
              'roll': face.headEulerAngleZ ?? 0.0,
              'pitch': face.headEulerAngleX ?? 0.0,
              'yaw': face.headEulerAngleY ?? 0.0,
            },
          },
        };
        _referenceAssetPath = imagePath;
        return true;
      }
    } catch (_) {
      // Nothing detected — handled below.
    }

    _reference = null;
    _referenceAssetPath = null;
    return false;
  }

  /// Analyzes one camera frame against the currently loaded reference.
  /// Returns null if nothing was detected in this frame (caller should
  /// keep showing the last known score rather than flashing to 0).
  Future<PoseMatchResult?> analyzeFrame(
    CameraImage image,
    int sensorOrientation,
  ) async {
    if (_reference == null) return null;
    final inputImage = inputImageFromCameraImage(image, sensorOrientation);
    if (inputImage == null) return null;

    final imageType = _reference!['image_type'] as String? ?? 'SELFIE';

    if (imageType == 'SELFIE') {
      return _analyzeFace(inputImage);
    }
    return _analyzeBody(inputImage);
  }

  // ---------------- SELFIE (face-only approximation) ---------------- //

  Future<PoseMatchResult?> _analyzeFace(InputImage inputImage) async {
    final faces = await _faceDetector.processImage(inputImage);
    if (faces.isEmpty) return null;
    final face = faces.first;

    final refFace = _reference!['face'] as Map<String, dynamic>?;
    if (refFace == null) return const PoseMatchResult(0);
    final refRotation = refFace['rotation'] as Map<String, dynamic>;

    // ML Kit gives Euler angles directly; roll = Z, pitch = X, yaw = Y.
    final curRoll = face.headEulerAngleZ ?? 0.0;
    final curPitch = face.headEulerAngleX ?? 0.0;
    final curYaw = face.headEulerAngleY ?? 0.0;

    final rollDiff = (( refRotation['roll'] as num).toDouble() - curRoll).abs();
    final pitchDiff = ((refRotation['pitch'] as num).toDouble() - curPitch).abs();
    final yawDiff = ((refRotation['yaw'] as num).toDouble() - curYaw).abs();
    final avgDiff = (rollDiff + pitchDiff + yawDiff) / 3;
    final rotationScore = max(0.0, 100 - avgDiff);

    final proximity = _estimateFaceProximity(face, inputImage.metadata?.size);

    // final_score mirrors face_similarity()'s 0.4 rotation weight but
    // folded to 100% here since center/size units don't translate 1:1
    // from the Python face-mesh normalization to mlkit bounding boxes.
    return PoseMatchResult(rotationScore, proximity: proximity);
  }

  /// Face bounding-box width as a fraction of frame width — a bigger face
  /// means the subject is closer to the camera.
  double? _estimateFaceProximity(Face face, Size? frameSize) {
    if (frameSize == null || frameSize.width <= 0) return null;
    return (face.boundingBox.width / frameSize.width).clamp(0.0, 1.0);
  }

  // ---------------- UPPER_BODY / FULL_BODY ---------------- //

  static const _importantLandmarks = <String, PoseLandmarkType>{
    'nose': PoseLandmarkType.nose,
    'left_shoulder': PoseLandmarkType.leftShoulder,
    'right_shoulder': PoseLandmarkType.rightShoulder,
    'left_elbow': PoseLandmarkType.leftElbow,
    'right_elbow': PoseLandmarkType.rightElbow,
    'left_wrist': PoseLandmarkType.leftWrist,
    'right_wrist': PoseLandmarkType.rightWrist,
    'left_hip': PoseLandmarkType.leftHip,
    'right_hip': PoseLandmarkType.rightHip,
    'left_knee': PoseLandmarkType.leftKnee,
    'right_knee': PoseLandmarkType.rightKnee,
    'left_ankle': PoseLandmarkType.leftAnkle,
    'right_ankle': PoseLandmarkType.rightAnkle,
  };

  Future<PoseMatchResult?> _analyzeBody(InputImage inputImage) async {
    final poses = await _poseDetector.processImage(inputImage);
    if (poses.isEmpty) return null;
    final pose = poses.first;

    final raw = <String, Map<String, double>>{};
    for (final entry in _importantLandmarks.entries) {
      final lm = pose.landmarks[entry.value];
      if (lm == null) return null;
      raw[entry.key] = {'x': lm.x, 'y': lm.y, 'visibility': lm.likelihood};
    }

    final proximity = _estimateBodyProximity(raw, inputImage.metadata?.size);

    final normalized = _normalizePose(raw);
    final angles = _extractAngles(normalized);

    final refBody = _reference!['body'] as Map<String, dynamic>?;
    if (refBody == null) return PoseMatchResult(0, proximity: proximity);

    final refLandmarks =
        (refBody['landmarks'] as Map<String, dynamic>).cast<String, dynamic>();
    final refAngles =
        (refBody['angles'] as Map<String, dynamic>).cast<String, dynamic>();

    final landmarkScore = _landmarkSimilarity(refLandmarks, normalized);
    final angleScore = _angleSimilarity(refAngles, angles);

    // Same 0.2 / 0.8 weighting as pose/pose_matcher.py.
    final finalScore = landmarkScore * 0.2 + angleScore * 0.8;
    return PoseMatchResult(finalScore, proximity: proximity);
  }

  /// Shoulder span (in the *raw*, un-normalized pixel coordinates ML Kit
  /// returns — before `_normalizePose` rescales everything to shoulder-width
  /// units) as a fraction of the frame width — a wider span means the
  /// subject is closer to the camera.
  double? _estimateBodyProximity(Map<String, Map<String, double>> raw, Size? frameSize) {
    if (frameSize == null || frameSize.width <= 0) return null;
    final left = raw['left_shoulder'];
    final right = raw['right_shoulder'];
    if (left == null || right == null) return null;
    final shoulderWidthPx = sqrt(
      pow(left['x']! - right['x']!, 2) + pow(left['y']! - right['y']!, 2),
    );
    return (shoulderWidthPx / frameSize.width).clamp(0.0, 1.0);
  }

  // Ports body_extractor.py normalize_pose(): hip-center + shoulder-width scale.
  Map<String, Map<String, double>> _normalizePose(
    Map<String, Map<String, double>> landmarks,
  ) {
    final leftHip = landmarks['left_hip']!;
    final rightHip = landmarks['right_hip']!;
    final centerX = (leftHip['x']! + rightHip['x']!) / 2;
    final centerY = (leftHip['y']! + rightHip['y']!) / 2;

    final leftShoulder = landmarks['left_shoulder']!;
    final rightShoulder = landmarks['right_shoulder']!;
    var shoulderWidth = sqrt(
      pow(leftShoulder['x']! - rightShoulder['x']!, 2) +
          pow(leftShoulder['y']! - rightShoulder['y']!, 2),
    );
    if (shoulderWidth < 1e-6) shoulderWidth = 1;

    final normalized = <String, Map<String, double>>{};
    landmarks.forEach((name, point) {
      normalized[name] = {
        'x': (point['x']! - centerX) / shoulderWidth,
        'y': (point['y']! - centerY) / shoulderWidth,
        'visibility': point['visibility']!,
      };
    });
    return normalized;
  }

  double _angle(Map<String, double> a, Map<String, double> b, Map<String, double> c) {
    final baX = a['x']! - b['x']!;
    final baY = a['y']! - b['y']!;
    final bcX = c['x']! - b['x']!;
    final bcY = c['y']! - b['y']!;
    final dot = baX * bcX + baY * bcY;
    final magBa = sqrt(baX * baX + baY * baY);
    final magBc = sqrt(bcX * bcX + bcY * bcY);
    if (magBa == 0 || magBc == 0) return 0;
    var cosine = dot / (magBa * magBc);
    cosine = cosine.clamp(-1.0, 1.0);
    return acos(cosine) * 180 / pi;
  }

  // Ports body_extractor.py extract_angles() — same 8 joint angles.
  Map<String, double> _extractAngles(Map<String, Map<String, double>> lm) {
    return {
      'left_elbow': _angle(lm['left_shoulder']!, lm['left_elbow']!, lm['left_wrist']!),
      'right_elbow': _angle(lm['right_shoulder']!, lm['right_elbow']!, lm['right_wrist']!),
      'left_shoulder': _angle(lm['left_elbow']!, lm['left_shoulder']!, lm['left_hip']!),
      'right_shoulder': _angle(lm['right_elbow']!, lm['right_shoulder']!, lm['right_hip']!),
      'left_knee': _angle(lm['left_hip']!, lm['left_knee']!, lm['left_ankle']!),
      'right_knee': _angle(lm['right_hip']!, lm['right_knee']!, lm['right_ankle']!),
      'left_hip': _angle(lm['left_shoulder']!, lm['left_hip']!, lm['left_knee']!),
      'right_hip': _angle(lm['right_shoulder']!, lm['right_hip']!, lm['right_knee']!),
    };
  }

  // Ports pose_matcher.py landmark_similarity().
  double _landmarkSimilarity(
    Map<String, dynamic> reference,
    Map<String, Map<String, double>> current,
  ) {
    double totalDistance = 0;
    int count = 0;
    reference.forEach((name, refRaw) {
      final ref = (refRaw as Map).cast<String, dynamic>();
      final cur = current[name];
      if (cur == null) return;
      final refVis = (ref['visibility'] as num).toDouble();
      final curVis = cur['visibility']!;
      if (refVis < 0.5 || curVis < 0.5) return;
      final dx = (ref['x'] as num).toDouble() - cur['x']!;
      final dy = (ref['y'] as num).toDouble() - cur['y']!;
      totalDistance += sqrt(dx * dx + dy * dy);
      count++;
    });
    if (count == 0) return 0;
    final avg = totalDistance / count;
    return max(0.0, 100 - avg * 100);
  }

  // Ports pose_matcher.py angle_similarity().
  double _angleSimilarity(Map<String, dynamic> reference, Map<String, double> current) {
    double totalDiff = 0;
    int count = 0;
    reference.forEach((name, value) {
      final cur = current[name];
      if (cur == null) return;
      totalDiff += ((value as num).toDouble() - cur).abs();
      count++;
    });
    if (count == 0) return 0;
    final avg = totalDiff / count;
    return max(0.0, 100 - avg * 100);
  }

  Future<void> dispose() async {
    await _poseDetector.close();
    await _faceDetector.close();
    await _referencePoseDetector.close();
    await _referenceFaceDetector.close();
  }
}
