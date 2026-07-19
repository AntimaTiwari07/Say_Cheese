// lib/services/ml_kit_image_utils.dart

import 'dart:io';

import 'package:camera/camera.dart';
import 'package:google_mlkit_commons/google_mlkit_commons.dart';
import 'package:flutter/services.dart';

InputImage? inputImageFromCameraImage(
  CameraImage image,
  int sensorOrientation,
  {
    CameraLensDirection? lensDirection,
    DeviceOrientation? deviceOrientation,
  }
) {
  final deviceRotation = switch (deviceOrientation) {
    DeviceOrientation.landscapeLeft => 90,
    DeviceOrientation.portraitDown => 180,
    DeviceOrientation.landscapeRight => 270,
    _ => 0,
  };
  final rotationDegrees = lensDirection == CameraLensDirection.front
      ? (sensorOrientation + deviceRotation) % 360
      : (sensorOrientation - deviceRotation + 360) % 360;
  final imageRotation =
      InputImageRotationValue.fromRawValue(rotationDegrees) ??
      InputImageRotation.rotation0deg;

  final inputImageFormat =
      InputImageFormatValue.fromRawValue(image.format.raw);

  // ML Kit accepts one contiguous buffer: NV21 on Android and BGRA8888 on
  // iOS. Concatenating YUV planes produces an invalid buffer and results in
  // InputImageConverterError.
  final supportedFormat = Platform.isAndroid
      ? InputImageFormat.nv21
      : InputImageFormat.bgra8888;
  if (inputImageFormat != supportedFormat || image.planes.length != 1) {
    return null;
  }

  return InputImage.fromBytes(
    bytes: image.planes.first.bytes,
    metadata: InputImageMetadata(
      size: Size(
        image.width.toDouble(),
        image.height.toDouble(),
      ),
      rotation: imageRotation,
      format: supportedFormat,
      bytesPerRow: image.planes.first.bytesPerRow,
    ),
  );
}
