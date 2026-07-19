// lib/services/gesture_service.dart

import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

class GestureService {
  GestureService._();
  static final GestureService instance = GestureService._();

  static const _channel = MethodChannel('say_cheese/gesture');

  bool _initialized = false;
  bool _busy = false;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  int _targetIntervalMs = 180; // Gesture actions do not need every preview frame.

  final _controller = StreamController<String>.broadcast();

  // Dynamic configuration thresholds (can be updated from Settings or runtime)
  double minHandDetectionConfidence = 0.4;
  double minHandTrackingConfidence = 0.4;
  double minPresenceConfidence = 0.4;

  // Debounce & Cooldown state
  static const int _requiredConsecutiveFrames = 3;
  static const Duration _cooldownDuration = Duration(milliseconds: 1000);
  
  String _lastGesture = 'None';
  int _gestureCount = 0;
  String _currentFilteredGesture = 'None';
  DateTime _lastTriggerTime = DateTime.fromMillisecondsSinceEpoch(0);

  Stream<String> get gestureStream => _controller.stream;
  bool get isInitialized => _initialized;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await _channel.invokeMethod('initialize');
      _initialized = true;
    } on PlatformException catch (e) {
      throw StateError('Gesture model unavailable: ${e.message}');
    }
  }

  /// Releases the native MediaPipe model when Gesture Camera is not visible.
  /// The stream remains usable when this mode is opened again.
  Future<void> deactivate() async {
    if (!_initialized) return;
    try {
      await _channel.invokeMethod<void>('dispose');
    } finally {
      _initialized = false;
      _busy = false;
    }
  }

  /// Feed this from CameraController.startImageStream().
  /// Throttled dynamically depending on device capability.
  void submitFrame(CameraImage image, int sensorOrientation) {
    if (!_initialized || _busy) return;
    final now = DateTime.now();
    if (now.difference(_lastSent).inMilliseconds < _targetIntervalMs) return;
    _lastSent = now;
    _busy = true;
    _classify(image, sensorOrientation).whenComplete(() => _busy = false);
  }

  Future<void> _classify(CameraImage image, int sensorOrientation) async {
    final stopwatch = Stopwatch()..start();
    try {
      final planes = image.planes;
      final Uint8List y = planes[0].bytes;
      final Uint8List u = planes.length > 1 ? planes[1].bytes : Uint8List(0);
      final Uint8List v = planes.length > 2 ? planes[2].bytes : Uint8List(0);

      final result = await _channel.invokeMethod<String>('classifyFrame', {
        'y': y,
        'u': u,
        'v': v,
        'width': image.width,
        'height': image.height,
        'yRowStride': planes[0].bytesPerRow,
        'uvRowStride': planes.length > 1 ? planes[1].bytesPerRow : 0,
        'uvPixelStride': planes.length > 1 ? planes[1].bytesPerPixel ?? 1 : 1,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'rotationDegrees': sensorOrientation,
        'minHandDetectionConfidence': minHandDetectionConfidence,
        'minHandTrackingConfidence': minHandTrackingConfidence,
        'minPresenceConfidence': minPresenceConfidence,
      });

      stopwatch.stop();
      final latency = stopwatch.elapsedMilliseconds;
      
      // Leave time for camera preview and UI between expensive native calls.
      _targetIntervalMs = (latency + 80).clamp(150, 250);

      if (result != null && result.isNotEmpty && result != 'None') {
        _onGestureDetected(result);
      } else {
        _onGestureDetected('None');
      }
    } catch (_) {
      // Keep stream alive on error
    }
  }

  void _onGestureDetected(String gesture) {
    final now = DateTime.now();

    if (gesture == _lastGesture) {
      _gestureCount++;
    } else {
      _lastGesture = gesture;
      _gestureCount = 1;
    }

    if (_gestureCount >= _requiredConsecutiveFrames) {
      if (_currentFilteredGesture != gesture) {
        // Enforce cooldown for triggering non-None gestures
        if (gesture != 'None' && now.difference(_lastTriggerTime) < _cooldownDuration) {
          return;
        }

        _currentFilteredGesture = gesture;
        _controller.add(gesture);

        if (gesture != 'None') {
          _lastTriggerTime = now;
        }
      }
    }
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}
