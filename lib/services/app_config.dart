// lib/services/app_config.dart
//
// Reads the Groq API key from a local .env file (via flutter_dotenv) so it
// works in a normal installed APK — no PC / USB / --dart-define needed.
// Falls back to a compile-time --dart-define for CI/advanced use, and to
// empty (Groq disabled, offline command parsing still works) if neither
// is set.
import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  const AppConfig._();

  static const String _dartDefineKey = String.fromEnvironment('GROQ_API_KEY');

  /// Call once, before runApp(), from main.dart. Safe to call even if
  /// `.env` is missing or empty — never throws.
  static Future<void> load() async {
    try {
      await dotenv.load(fileName: '.env');
    } catch (_) {
      // No .env file bundled/found — that's fine, dart-define or "no key"
      // paths below still work.
    }
  }

  static String get groqApiKey {
    final fromEnvFile = dotenv.isInitialized ? (dotenv.env['GROQ_API_KEY'] ?? '') : '';
    if (fromEnvFile.trim().isNotEmpty) return fromEnvFile.trim();
    return _dartDefineKey;
  }

  static bool get hasGroqApiKey => groqApiKey.trim().isNotEmpty;
}
