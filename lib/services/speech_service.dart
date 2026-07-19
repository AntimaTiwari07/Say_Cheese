import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

enum SpeechAvailability { available, unavailable, permissionDenied }

/// Android's built-in speech recognizer bridge. The public API is kept stable
/// so callers do not depend on the recognition engine in use.
class SpeechService {
  SpeechService._() {
    _events.receiveBroadcastStream().listen(_handleEvent);
  }

  static final SpeechService instance = SpeechService._();
  static const MethodChannel _channel = MethodChannel('say_cheese/speech');
  static const EventChannel _events = EventChannel('say_cheese/speech_events');

  bool _isListening = false;
  void Function(String text, bool isFinal, {double? confidence})? _onResult;
  void Function()? _onDone;
  void Function(String error)? _onError;

  bool get isListening => _isListening;

  Future<SpeechAvailability> initialize() async {
    final status = await Permission.microphone.request();
    if (!status.isGranted) return SpeechAvailability.permissionDenied;
    try {
      final available = await _channel.invokeMethod<bool>('isAvailable') ?? false;
      return available ? SpeechAvailability.available : SpeechAvailability.unavailable;
    } on PlatformException {
      return SpeechAvailability.unavailable;
    }
  }

  Future<void> startListening({
    required void Function(String text, bool isFinal, {double? confidence}) onResult,
    required void Function() onDone,
    required void Function(String error) onError,
  }) async {
    if (_isListening) return;
    final availability = await initialize();
    if (availability == SpeechAvailability.permissionDenied) {
      onError('Microphone permission is required for voice commands.');
      return;
    }
    if (availability != SpeechAvailability.available) {
      onError('Android speech recognition is not available on this device.');
      return;
    }
    _onResult = onResult;
    _onDone = onDone;
    _onError = onError;
    _isListening = true;
    try {
      await _channel.invokeMethod<void>('startListening');
    } on PlatformException catch (e) {
      _finishWithError(e.message ?? 'Could not start speech recognition.');
    }
  }

  Future<void> stopListening() async {
    if (!_isListening) return;
    try {
      await _channel.invokeMethod<void>('stopListening');
    } on PlatformException catch (e) {
      _finishWithError(e.message ?? 'Could not stop speech recognition.');
    }
  }

  Future<void> cancel() async {
    if (!_isListening) return;
    try {
      await _channel.invokeMethod<void>('cancel');
    } catch (_) {}
    _clearCallbacks();
  }

  void _handleEvent(dynamic event) {
    if (event is! Map || !_isListening) return;
    switch (event['type']) {
      case 'result':
        final rawConfidence = event['confidence'];
        final confidence = rawConfidence is num ? rawConfidence.toDouble() : null;
        _onResult?.call(
          event['text'] as String? ?? '',
          event['isFinal'] == true,
          confidence: confidence,
        );
        break;
      case 'done':
        final onDone = _onDone;
        _clearCallbacks();
        onDone?.call();
        break;
      case 'error':
        _finishWithError(event['message'] as String? ?? 'Speech recognition failed.');
        break;
    }
  }

  void _finishWithError(String message) {
    final onError = _onError;
    _clearCallbacks();
    onError?.call(message);
  }

  void _clearCallbacks() {
    _isListening = false;
    _onResult = null;
    _onDone = null;
    _onError = null;
  }
}
