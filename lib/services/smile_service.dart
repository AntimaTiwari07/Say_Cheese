// lib/services/smile_service.dart

import 'package:camera/camera.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'ml_kit_image_utils.dart';
import 'package:flutter/services.dart';

class SmileService {
  SmileService._();
  static final SmileService instance = SmileService._();

  final FaceDetector _detector = FaceDetector(
    options: FaceDetectorOptions(
      performanceMode: FaceDetectorMode.fast,
      enableClassification: true,
      minFaceSize: 0.1, // more sensitive to further faces
    ),
  );

  static const double _smileThreshold = 0.7; // tune to taste
  static const Duration _cooldown = Duration(seconds: 3);
  static const double _smoothingFactor = 0.4; // EMA factor

  double _smoothedSmileProb = 0.0;
  bool _smileLatched = false;
  DateTime _lastCaptureTime = DateTime.fromMillisecondsSinceEpoch(0);
  int _noFaceFrames = 0;

  /// Returns true exactly once per smile "event" (mirrors smile_capture /
  /// last_capture_time in detection/smile.py). Caller should trigger a
  /// capture whenever this returns true.
  Future<bool> checkFrame(
    CameraImage image,
    int sensorOrientation, {
    CameraLensDirection? lensDirection,
    DeviceOrientation? deviceOrientation,
  }) async {
    final inputImage = inputImageFromCameraImage(
      image,
      sensorOrientation,
      lensDirection: lensDirection,
      deviceOrientation: deviceOrientation,
    );
    if (inputImage == null) return false;

    final faces = await _detector.processImage(inputImage);
    if (faces.isEmpty) {
      _noFaceFrames++;
      // Wait for 5 consecutive empty frames (~1 second) before resetting smile probability
      if (_noFaceFrames >= 5) {
        _smoothedSmileProb = 0.0;
        _smileLatched = false;
      }
      return false;
    }

    _noFaceFrames = 0;

    double maxSmileProb = 0.0;
    for (final face in faces) {
      final prob = face.smilingProbability ?? 0.0;
      if (prob > maxSmileProb) {
        maxSmileProb = prob;
      }
    }

    _smoothedSmileProb = _smoothedSmileProb * (1 - _smoothingFactor) + maxSmileProb * _smoothingFactor;

    final smiling = _smoothedSmileProb > _smileThreshold;
    if (!smiling) {
      _smileLatched = false;
      return false;
    }

    final now = DateTime.now();
    if (!_smileLatched && now.difference(_lastCaptureTime) > _cooldown) {
      _smileLatched = true;
      _lastCaptureTime = now;
      return true;
    }
    return false;
  }

  Future<void> dispose() async {
    await _detector.close();
  }
}
