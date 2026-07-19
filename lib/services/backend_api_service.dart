/// Contract for talking to the Python OpenCV / MediaPipe backend.
///
/// NONE of this is wired up yet — every method throws [UnimplementedError].
/// It exists so every feature screen can be built against a stable
/// interface now, and swapped to real HTTP/WebSocket calls one endpoint
/// at a time during the integration steps, without touching UI code.
///
/// Suggested backend shape (turns your existing scripts into a small
/// FastAPI/Flask service run alongside the OpenCV loop):
///   POST   /capture                -> save_picture()                -> {path}
///   POST   /recording/start        -> start_recording()
///   POST   /recording/stop         -> stop_recording()               -> {path}
///   GET    /gallery                -> list files in Gallery/         -> [{path, type, createdAt}]
///   POST   /enhance   {path}       -> image_enhancer.enhance_image() -> {path}
///   POST   /pose/similarity {img}  -> selfie_matcher.calculate_similarity() -> {final_score, ...}
///   WS     /gesture/stream         -> gesture_thread / detect_gesture()     -> {gesture}
///   WS     /smile/stream           -> detection.smile.detect_smile()        -> {smiling: bool}
///   WS     /voice/stream           -> voice/speech.listen()                 -> {command}
///   WS     /camera/frames          -> live JPEG frames from cv2.VideoCapture(0)
abstract class BackendApiService {
  Future<String> capturePhoto();
  Future<void> startRecording();
  Future<String> stopRecording();
  Future<List<Map<String, dynamic>>> listGallery();
  Future<String> enhanceImage(String path);
  Future<Map<String, dynamic>> poseSimilarity(String imagePath, String referenceId);

  /// Live frame stream from the backend's camera loop (used until/unless
  /// the app captures frames itself via the `camera` plugin).
  Stream<List<int>> frameStream();

  /// Gesture recognizer results, mirroring `detection/gesture.py`.
  Stream<String> gestureStream();

  /// Smile boolean events, mirroring `detection/smile.py`.
  Stream<bool> smileStream();

  /// Recognized voice commands, mirroring `voice/speech.py`.
  Stream<String> voiceCommandStream();
}

class UnimplementedBackendApiService implements BackendApiService {
  @override
  Future<String> capturePhoto() => throw UnimplementedError('Wire up in Step 1: Timer Camera');

  @override
  Future<void> startRecording() => throw UnimplementedError('Wire up in Step 8: Video Recording');

  @override
  Future<String> stopRecording() => throw UnimplementedError('Wire up in Step 8: Video Recording');

  @override
  Future<List<Map<String, dynamic>>> listGallery() =>
      throw UnimplementedError('Wire up in Step 6: Gallery');

  @override
  Future<String> enhanceImage(String path) =>
      throw UnimplementedError('Wire up in Step 7: AI Enhancement');

  @override
  Future<Map<String, dynamic>> poseSimilarity(String imagePath, String referenceId) =>
      throw UnimplementedError('Wire up in Step 2: Pose Recommendation');

  @override
  Stream<List<int>> frameStream() => throw UnimplementedError('Camera feed not yet connected');

  @override
  Stream<String> gestureStream() => throw UnimplementedError('Wire up in Step 3: Gesture Camera');

  @override
  Stream<bool> smileStream() => throw UnimplementedError('Wire up in Step 4: Smile Detection');

  @override
  Stream<String> voiceCommandStream() => throw UnimplementedError('Wire up in Step 5: Voice Capture');
}
