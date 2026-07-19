// lib/services/voice_command_parser.dart
//
// Fully offline, zero-network keyword matcher. This is the primary path
// for Voice Capture — fast, free, and works without the Groq fallback
// entirely if you never configure an API key.
//
// EXTENDING: to add a new command, either add more trigger phrases to
// an existing CameraActionType's list below, or add a new entry to the
// enum (camera_command.dart) + a new list here.
import '../models/camera_command.dart';

class VoiceCommandParser {
  const VoiceCommandParser._();

  // Checked first — "open X" / "go to X" always wins over anything else,
  // even if a mode name happens to contain another trigger word.
  static final Map<CameraActionType, List<String>> _navigationPhrases = {
    CameraActionType.openGestureCamera: [
      'gesture camera',
      'gesture cam',
      'gasture camera',
      'open gesture',
    ],
    CameraActionType.openTimerCamera: [
      'timer camera',
      'open timer',
      'photo mode',
      'burst mode',
    ],
    CameraActionType.openPoseRecommendation: [
      'pose recommendation',
      'pose mode',
      'open pose',
    ],
    CameraActionType.openSmileDetection: [
      'smile detection',
      'smile mode',
      'open smile',
    ],
    CameraActionType.openVoiceCapture: [
      'voice capture',
      'voice mode',
      'open voice',
    ],
    CameraActionType.openVideoRecording: [
      'video recording screen',
      'open video recording',
    ],
    CameraActionType.openGallery: [
      'open gallery',
      'show gallery',
      'go to gallery',
      'show my photos',
      'show my pictures',
    ],
    CameraActionType.openSettings: [
      'open settings',
      'go to settings',
      'show settings',
    ],
    CameraActionType.openHome: [
      'go home',
      'open home',
      'go to home screen',
    ],
  };

  static const List<String> _poseSuggestionPhrases = [
    'suggest me some standing pose',
    'suggest a standing pose',
    'suggest some poses',
    'suggest poses',
    'suggest a pose',
    'pose ideas',
    'pose suggestions',
    'standing pose ideas',
    'how should i pose',
    'how should i stand',
  ];

  // Video phrases are checked BEFORE photo phrases (see parse() below) so a
  // sentence that mentions a video verb never gets misrouted to a photo
  // capture just because it also loosely resembles a photo trigger.
  static final Map<CameraActionType, List<String>> _videoPhrases = {
    CameraActionType.stopVideo: [
      'stop recording',
      'stop video',
      'end recording',
      'finish recording',
    ],
    CameraActionType.startVideo: [
      'start recording',
      'start video',
      'record video',
      'begin recording',
      'make a video',
      'make video',
      'make a clip',
      'make clip',
      'shoot a video',
      'shoot video',
      'record a video',
      'record clip',
      'capture a video',
      'take a video',
      'take video',
      // Bare "record" (e.g. "record for 20 seconds") — kept last/shortest
      // so any more specific phrase above always wins the match first.
      'record',
    ],
  };

  // Noun words that, combined with a quantity, mean "N photos" — used both
  // to trigger capturePhoto and to anchor _extractCount.
  static const List<String> _photoNouns = [
    'photos',
    'photo',
    'pictures',
    'picture',
    'pics',
    'pic',
    'selfies',
    'selfie',
    'shots',
    'shot',
    'images',
    'image',
    'snaps',
    'snap',
  ];

  static final Map<CameraActionType, List<String>> _phrases = {
    CameraActionType.capturePhoto: [
      'click',
      'capture',
      'take photo',
      'take a photo',
      'take picture',
      'take a picture',
      'selfie',
      'take a selfie',
      'cheese',
      ..._photoNouns,
    ],
    CameraActionType.flashOn: [
      'flash on',
      'turn on flash',
      'enable flash',
    ],
    CameraActionType.flashOff: [
      'flash off',
      'turn off flash',
      'disable flash',
    ],
    CameraActionType.switchCamera: [
      'switch camera',
      'flip camera',
      'switch to front camera',
      'switch to back camera',
    ],
    CameraActionType.zoomIn: ['zoom in'],
    CameraActionType.zoomOut: ['zoom out'],
  };

  // Matches "3 sec", "3 seconds", "3s", "three second" style durations so
  // "make a video of 3 sec" / "make a 3 second clip" work fully offline.
  static final RegExp _secondsPattern =
      RegExp(r'(\d+)\s*(?:s|sec|secs|second|seconds)\b');

  // "5 photos", "10 selfies" — a digit directly tied to a photo noun. This
  // is the highest-confidence count signal since it can't be confused with
  // an unrelated number elsewhere in the sentence (a delay, a time, etc).
  static final RegExp _digitCountNearNoun = RegExp(
    r'(\d+)\s*(?:' + _photoNouns.join('|') + r')\b',
  );

  // Spoken number words, longest phrase first so "a couple of" is tried
  // before "a" / "couple" individually.
  static const Map<String, int> _wordNumbers = {
    'a couple of': 2,
    'a couple': 2,
    'a few': 3,
    'a dozen': 12,
    'twenty': 20,
    'nineteen': 19,
    'eighteen': 18,
    'seventeen': 17,
    'sixteen': 16,
    'fifteen': 15,
    'fourteen': 14,
    'thirteen': 13,
    'twelve': 12,
    'eleven': 11,
    'ten': 10,
    'nine': 9,
    'eight': 8,
    'seven': 7,
    'six': 6,
    'five': 5,
    'four': 4,
    'three': 3,
    'two': 2,
    'one': 1,
    'a single': 1,
    'a': 1,
    'an': 1,
  };

  static RegExp? _wordNumberNearNounPattern;
  static RegExp _wordNumberNearNoun() {
    // Built lazily/once: (?:word1|word2|...)\s+(?:photos|photo|...)
    return _wordNumberNearNounPattern ??= RegExp(
      r'\b(' +
          _wordNumbers.keys.map(RegExp.escape).join('|') +
          r')\s+(?:' +
          _photoNouns.join('|') +
          r')\b',
    );
  }

  static RegExp? _standaloneWordNumberPattern;
  static RegExp _standaloneWordNumber() {
    return _standaloneWordNumberPattern ??= RegExp(
      r'\b(' + _wordNumbers.keys.map(RegExp.escape).join('|') + r')\b',
    );
  }

  /// Returns a matching command for simple, fixed-phrase speech, or null
  /// if nothing matched — callers should fall back to the Groq NLU parser
  /// for anything more complex this fixed list can't cover.
  static CameraCommand? parse(String spokenText) {
    final text = _normalize(spokenText);
    if (text.isEmpty) return null;

    // 1. Navigation always wins — "open X" should never be swallowed by a
    // trigger word that happens to appear inside the mode's own name.
    for (final entry in _navigationPhrases.entries) {
      for (final phrase in entry.value) {
        if (_containsPhrase(text, phrase)) {
          return CameraCommand(action: entry.key, confidence: _confidenceFor(phrase, text));
        }
      }
    }

    // 2. Pose suggestions are a content request, not a device action.
    for (final phrase in _poseSuggestionPhrases) {
      if (_containsPhrase(text, phrase)) {
        return CameraCommand(
          action: CameraActionType.suggestPoses,
          confidence: _confidenceFor(phrase, text),
        );
      }
    }

    // 3. Video commands are checked before photo commands so "take a
    // video" / "record video for 20 seconds" can never be misread as a
    // photo capture. Longer/more specific phrases are tried first within
    // each action so "stop recording" beats a looser partial match.
    for (final entry in _videoPhrases.entries) {
      final sorted = [...entry.value]..sort((a, b) => b.length.compareTo(a.length));
      for (final phrase in sorted) {
        if (!_containsPhrase(text, phrase)) continue;
        final action = entry.key;
        final confidence = _confidenceFor(phrase, text);
        if (action == CameraActionType.startVideo) {
          return CameraCommand(
            action: action,
            durationSeconds: _extractSeconds(text),
            confidence: confidence,
          );
        }
        return CameraCommand(action: action, confidence: confidence);
      }
    }

    // 4. Photo capture, including "click my 5 photos" / "take 3 photos" /
    // "capture five pictures" / "click 10 selfies" / "take one picture"
    // quantity parsing.
    for (final entry in _phrases.entries) {
      final sorted = [...entry.value]..sort((a, b) => b.length.compareTo(a.length));
      for (final phrase in sorted) {
        if (!_containsPhrase(text, phrase)) continue;
        final action = entry.key;
        final confidence = _confidenceFor(phrase, text);
        if (action == CameraActionType.capturePhoto) {
          final count = _extractCount(text);
          return CameraCommand(
            action: action,
            delaySeconds: _extractSeconds(text),
            count: count,
            // An explicit quantity ("5 photos") is a much stronger signal
            // of real intent than the bare trigger word alone, even if
            // that word itself is short/ambiguous — trust it more.
            confidence: count != null && count > 1 ? 0.95 : confidence,
          );
        }
        return CameraCommand(action: action, confidence: confidence);
      }
    }
    return null;
  }

  static String _normalize(String spokenText) {
    return spokenText.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Word-boundary substring match — prevents a short trigger like "an"
  /// (inside "a"-family word numbers) or "click" from firing on part of an
  /// unrelated longer word.
  static bool _containsPhrase(String text, String phrase) {
    final pattern = RegExp(r'(?<![a-z0-9])' + RegExp.escape(phrase) + r'(?![a-z0-9])');
    return pattern.hasMatch(text);
  }

  /// Confidence scoring: a long, specific multi-word phrase is more
  /// confident than a short single-word one (e.g. "take a selfie" vs. bare
  /// "click"), since short triggers are more likely to be a coincidental
  /// partial match on noisy speech-to-text output.
  static double _confidenceFor(String phrase, String text) {
    if (phrase == text) return 1.0;
    final wordCount = phrase.split(' ').length;
    if (wordCount >= 3) return 0.95;
    if (wordCount == 2) return 0.85;
    // Single-word triggers ("click", "cheese", "selfie"...) are the most
    // ambiguous — still usable, but a caller wanting extra safety can
    // treat sub-0.7 as "maybe confirm with Groq".
    return 0.65;
  }

  static int? _extractSeconds(String text) {
    final match = _secondsPattern.firstMatch(text);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  /// Extracts a requested photo count from phrases like "5 photos",
  /// "five pictures", "10 selfies", "one picture". Falls back to a bare
  /// number anywhere in the sentence ("click 5") if no noun is attached,
  /// then to null (meaning "just one photo") if nothing numeric is found.
  static int? _extractCount(String text) {
    final digitNearNoun = _digitCountNearNoun.firstMatch(text);
    if (digitNearNoun != null) {
      return int.tryParse(digitNearNoun.group(1)!);
    }

    final wordNearNoun = _wordNumberNearNoun().firstMatch(text);
    if (wordNearNoun != null) {
      return _wordNumbers[wordNearNoun.group(1)];
    }

    // Bare digit anywhere, e.g. "click 5" with no noun spoken — but NOT one
    // that's actually a delay/duration ("after 3 seconds"), so that number
    // doesn't get double-counted as both the timer and the photo count.
    final bareDigit = RegExp(r'\b(\d+)\b(?!\s*(?:s\b|secs?\b|seconds?\b))').firstMatch(text);
    if (bareDigit != null) {
      return int.tryParse(bareDigit.group(1)!);
    }

    // Bare word-number anywhere, e.g. "take five" — skip 'a'/'an' here on
    // their own since they're far too likely to be an unrelated article
    // ("take a photo" should stay count=1 via the default, not misparsed).
    final bareWord = _standaloneWordNumber().firstMatch(text);
    if (bareWord != null && bareWord.group(1) != 'a' && bareWord.group(1) != 'an') {
      return _wordNumbers[bareWord.group(1)];
    }

    return null;
  }
}
