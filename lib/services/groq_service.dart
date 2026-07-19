// lib/services/groq_service.dart
//
// NEW FILE. Talks to Groq's OpenAI-compatible Chat Completions endpoint
// to convert natural-language phrasing into a structured CameraCommand.
// Deliberately has ZERO Flutter/UI imports — pure Dart + http, fully
// unit-testable in isolation, fully separated from the widget tree.
//
// IMPORTANT: this service NEVER calls into CameraService or any camera
// API. It only returns a CameraCommand; the caller (VoiceCaptureController)
// decides whether/how to execute it.
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/camera_command.dart';
import 'app_config.dart';

/// Base type for every failure mode this service can produce. Callers
/// should catch this (not raw Exception) so nothing here can crash the app.
abstract class GroqException implements Exception {
  final String message;
  const GroqException(this.message);
  @override
  String toString() => message;
}

class GroqMissingApiKeyException extends GroqException {
  const GroqMissingApiKeyException()
      : super('AI understanding isn\'t configured (missing Groq API key).');
}

class GroqNetworkException extends GroqException {
  const GroqNetworkException(super.message);
}

class GroqTimeoutException extends GroqException {
  const GroqTimeoutException() : super('The AI request timed out. Check your connection.');
}

class GroqInvalidResponseException extends GroqException {
  const GroqInvalidResponseException(super.message);
}

class GroqService {
  GroqService._();
  static final GroqService instance = GroqService._();

  static const _endpoint = 'https://api.groq.com/openai/v1/chat/completions';
  static const _model = 'llama-3.1-8b-instant';
  static const _requestTimeout = Duration(seconds: 12);

  static const String _systemPrompt =
      'You are a camera command parser. Convert the user\'s request into '
      'valid JSON only. Never include explanations, markdown, or extra '
      'text — return raw JSON only.\n\n'
      'The JSON object must have an "action" field, one of exactly: '
      '"capture_photo", "start_video", "stop_video", "flash_on", '
      '"flash_off", "switch_camera", "zoom_in", "zoom_out", '
      '"open_home", "open_timer_camera", "open_gesture_camera", '
      '"open_pose_recommendation", "open_smile_detection", '
      '"open_voice_capture", "open_video_recording", "open_gallery", '
      '"open_settings", "suggest_poses".\n'
      'Use the "open_*" actions when the user asks to open/go to/switch to '
      'a screen or mode by name. Use "suggest_poses" when the user asks for '
      'posing ideas/suggestions rather than a device action.\n'
      'Optionally include "delay" (integer seconds, self-timer before '
      'the first photo) and "count" (integer, how many photos were '
      'requested — default 1 if unspecified) for capture_photo; '
      '"duration" (integer seconds) for start_video; "interval" (integer '
      'seconds between shots) for a multi-photo capture_photo; and '
      '"camera" ("front" or "back") if a specific camera was requested.\n'
      'IMPORTANT: never confuse photo and video requests. Only use '
      '"capture_photo" for still images (photo/picture/selfie/shot/click). '
      'Only use "start_video"/"stop_video" when the user explicitly says '
      'record/video/clip/filming. A number before "photos/pictures/'
      'selfies/pics" is always the photo "count", never a "duration".\n\n'
      'Examples:\n'
      '"Take a selfie after five seconds" -> '
      '{"action": "capture_photo", "delay": 5, "camera": "front"}\n'
      '"Click my 5 photos" -> {"action": "capture_photo", "count": 5}\n'
      '"Take 3 photos" -> {"action": "capture_photo", "count": 3}\n'
      '"Capture five pictures" -> {"action": "capture_photo", "count": 5}\n'
      '"Click 10 selfies" -> {"action": "capture_photo", "count": 10}\n'
      '"Take one picture" -> {"action": "capture_photo", "count": 1}\n'
      '"Start recording for thirty seconds" -> '
      '{"action": "start_video", "duration": 30}\n'
      '"Make a video of 3 sec" -> {"action": "start_video", "duration": 3}\n'
      '"Open gesture camera" -> {"action": "open_gesture_camera"}\n'
      '"Suggest me some standing poses" -> {"action": "suggest_poses"}';

  /// Converts free-form natural language into a CameraCommand. Throws a
  /// [GroqException] subtype on any failure — never returns a partial or
  /// guessed result, and never throws a raw/uncaught exception type.
  Future<CameraCommand> parseCommand(String userText) async {
    if (!AppConfig.hasGroqApiKey) {
      throw const GroqMissingApiKeyException();
    }
    final trimmed = userText.trim();
    if (trimmed.isEmpty) {
      throw const GroqInvalidResponseException('No speech to interpret.');
    }

    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${AppConfig.groqApiKey}',
            },
            body: jsonEncode({
              'model': _model,
              'temperature': 0,
              'messages': [
                {'role': 'system', 'content': _systemPrompt},
                {'role': 'user', 'content': trimmed},
              ],
            }),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const GroqTimeoutException();
    } catch (e) {
      throw GroqNetworkException('Network unavailable: $e');
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const GroqMissingApiKeyException();
    }
    if (response.statusCode != 200) {
      throw GroqNetworkException('Groq API returned ${response.statusCode}.');
    }

    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>;
      final content = choices.first['message']['content'] as String;
      final cleaned = _stripMarkdownFences(content);
      final commandJson = jsonDecode(cleaned) as Map<String, dynamic>;
      final command = CameraCommand.fromJson(commandJson);
      if (command.action == CameraActionType.unknown) {
        throw const GroqInvalidResponseException('AI returned an unrecognized action.');
      }
      return command;
    } on GroqException {
      rethrow;
    } catch (_) {
      throw const GroqInvalidResponseException('Could not parse the AI\'s response.');
    }
  }

  static const String _poseSuggestionPrompt =
      'You are a friendly photography coach. Given a short spoken request, '
      'reply with 3 short, concrete posing tips as plain text — no markdown, '
      'no numbering symbols, one tip per line, each under 12 words. Never '
      'include any preamble like "Sure!" — start directly with the first tip.';

  /// Returns short, spoken-friendly posing suggestions as plain text.
  /// Throws a [GroqException] subtype on any failure — never a raw/uncaught
  /// exception type, and never partial/guessed output.
  Future<String> suggestPoses(String userText) async {
    if (!AppConfig.hasGroqApiKey) {
      throw const GroqMissingApiKeyException();
    }
    final trimmed = userText.trim().isEmpty ? 'Suggest some standing poses.' : userText.trim();

    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${AppConfig.groqApiKey}',
            },
            body: jsonEncode({
              'model': _model,
              'temperature': 0.6,
              'messages': [
                {'role': 'system', 'content': _poseSuggestionPrompt},
                {'role': 'user', 'content': trimmed},
              ],
            }),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const GroqTimeoutException();
    } catch (e) {
      throw GroqNetworkException('Network unavailable: $e');
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const GroqMissingApiKeyException();
    }
    if (response.statusCode != 200) {
      throw GroqNetworkException('Groq API returned ${response.statusCode}.');
    }

    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>;
      final content = (choices.first['message']['content'] as String).trim();
      if (content.isEmpty) {
        throw const GroqInvalidResponseException('AI returned an empty suggestion.');
      }
      return content;
    } on GroqException {
      rethrow;
    } catch (_) {
      throw const GroqInvalidResponseException('Could not parse the AI\'s response.');
    }
  }

  static const String _guidanceRewritePrompt =
      'You are a friendly photography coach giving one live posing cue. '
      'Rewrite the given instruction as a single short, warm, natural '
      'sentence with the exact same meaning, under 12 words. Plain text '
      'only — no markdown, no quotes, no preamble, one sentence only.';

  /// Rewrites a fixed rule-engine guidance sentence (e.g. "Raise your left
  /// hand.") into a more natural one, for the AI Pose Guidance feature.
  /// This is ALWAYS optional polish on top of the local rule engine's
  /// output, called at most a few times a minute by the caller's own
  /// rate limiting — never on the per-frame detection path. Throws a
  /// [GroqException] subtype on any failure; callers should treat that as
  /// "keep showing the rule-engine text" rather than surfacing an error.
  Future<String> rewriteGuidance(String ruleText) async {
    if (!AppConfig.hasGroqApiKey) {
      throw const GroqMissingApiKeyException();
    }
    final trimmed = ruleText.trim();
    if (trimmed.isEmpty) {
      throw const GroqInvalidResponseException('No guidance text to rewrite.');
    }

    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${AppConfig.groqApiKey}',
            },
            body: jsonEncode({
              'model': _model,
              'temperature': 0.5,
              'messages': [
                {'role': 'system', 'content': _guidanceRewritePrompt},
                {'role': 'user', 'content': trimmed},
              ],
            }),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const GroqTimeoutException();
    } catch (e) {
      throw GroqNetworkException('Network unavailable: $e');
    }

    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const GroqMissingApiKeyException();
    }
    if (response.statusCode != 200) {
      throw GroqNetworkException('Groq API returned ${response.statusCode}.');
    }

    try {
      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>;
      final content = (choices.first['message']['content'] as String).trim();
      if (content.isEmpty) {
        throw const GroqInvalidResponseException('AI returned an empty rewrite.');
      }
      return content.split('\n').first.trim();
    } on GroqException {
      rethrow;
    } catch (_) {
      throw const GroqInvalidResponseException('Could not parse the AI\'s response.');
    }
  }

  String _stripMarkdownFences(String text) {
    var t = text.trim();
    if (t.startsWith('```')) {
      t = t.replaceFirst(RegExp(r'^```(json)?'), '').trim();
      if (t.endsWith('```')) {
        t = t.substring(0, t.length - 3).trim();
      }
    }
    return t;
  }
}
