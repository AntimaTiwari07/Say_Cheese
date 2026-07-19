// lib/services/pose_guidance/guidance_generator.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Sits between RuleEngine (instant, every frame) and the UI. Two jobs:
//  1. De-duplication — only surfaces a new GuidanceResult when the
//     selected message actually changes, so the on-screen text never
//     flickers even though the rule engine re-evaluates every frame.
//  2. Optional, rate-limited Groq rewrite — turns the rule-engine's fixed
//     sentence into a more natural one. This NEVER runs per-frame and
//     NEVER blocks guidance: it's fired off in the background after a
//     message change, and if it fails/times out/is disabled, the original
//     rule-engine text is what's already on screen. Real-time inference
//     never depends on the network.
import 'dart:async';
import '../app_config.dart';
import '../groq_service.dart';
import 'guidance_messages.dart';
import 'rule_engine.dart';

/// What the UI actually renders for a given moment.
class GuidanceResult {
  final GuidanceMessage message;
  final String displayText;
  final bool isRewritten;

  const GuidanceResult({
    required this.message,
    required this.displayText,
    this.isRewritten = false,
  });

  GuidanceResult copyWith({String? displayText, bool? isRewritten}) => GuidanceResult(
        message: message,
        displayText: displayText ?? this.displayText,
        isRewritten: isRewritten ?? this.isRewritten,
      );
}

class GuidanceGenerator {
  GuidanceGenerator({
    GroqService? groqService,
    bool enableGroqRewrite = true,
    Duration rewriteCooldown = const Duration(seconds: 8),
    Duration stabilizeWindow = const Duration(milliseconds: 400),
    Duration minDisplayDuration = const Duration(seconds: 2),
  })  : _groq = groqService ?? GroqService.instance,
        _enableGroqRewrite = enableGroqRewrite,
        _rewriteCooldown = rewriteCooldown,
        _stabilizeWindow = stabilizeWindow,
        _minDisplayDuration = minDisplayDuration;

  final GroqService _groq;
  final bool _enableGroqRewrite;
  final Duration _rewriteCooldown;

  /// The rule engine re-evaluates every analyzed frame (10 FPS) and, even
  /// with the pose smoother in place, its top pick can still flip for a
  /// frame or two right at a decision boundary (e.g. two deviations of
  /// near-equal magnitude). A candidate must win [_stabilizeWindow] worth
  /// of consecutive evaluations before it's allowed to become the
  /// on-screen message — this is the "don't repeat 'wrong elbow' three
  /// times, only update after stable detection" requirement.
  final Duration _stabilizeWindow;

  /// Once shown, a message stays on screen at least this long even if a
  /// different candidate stabilizes in the meantime — gives the user time
  /// to actually read and act on it instead of it being swapped out from
  /// under them.
  final Duration _minDisplayDuration;

  String? _lastMessageId;
  DateTime _lastRewriteAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _rewriteToken = 0;

  String? _pendingId;
  DateTime? _pendingSince;
  DateTime _shownSince = DateTime.fromMillisecondsSinceEpoch(0);

  /// Messages that must pre-empt the stabilize/min-display gating and show
  /// immediately: they're time-critical (synced with an imminent
  /// auto-capture) and, being derived from a high `overallScore`, are
  /// already backed by several frames of good, consistent tracking.
  static const Set<String> _immediateIds = {kCaptureMessageId, kNearMatchMessageId};

  /// Feeds one rule-engine decision in. Returns a new [GuidanceResult] only
  /// when a message change has both stabilized (won [_stabilizeWindow]
  /// worth of consecutive frames) and the previously-shown message has
  /// been up for at least [_minDisplayDuration]; returns null otherwise
  /// (caller should keep showing what it already has — this is what
  /// prevents on-screen flicker).
  GuidanceResult? update(GuidanceDecision decision, {DateTime? now}) {
    final time = now ?? DateTime.now();
    final id = decision.message.id;

    if (id == _lastMessageId) {
      // Rule engine re-confirmed the message already on screen — nothing
      // pending, nothing to change.
      _pendingId = null;
      _pendingSince = null;
      return null;
    }

    if (!_immediateIds.contains(id)) {
      if (_pendingId != id) {
        _pendingId = id;
        _pendingSince = time;
        return null; // just started being a candidate; not stable yet
      }
      if (time.difference(_pendingSince!) < _stabilizeWindow) {
        return null; // still within the stabilize window
      }
      if (_lastMessageId != null && time.difference(_shownSince) < _minDisplayDuration) {
        return null; // current message hasn't been up long enough yet
      }
    }

    _lastMessageId = id;
    _shownSince = time;
    _pendingId = null;
    _pendingSince = null;
    _rewriteToken++; // invalidates any in-flight rewrite for the old message
    return GuidanceResult(message: decision.message, displayText: decision.message.text);
  }

  /// Optionally rewrites [result]'s rule-engine text into a more natural
  /// sentence via Groq. Rate-limited and best-effort: on missing API key,
  /// network failure, timeout, or if a newer message has since been
  /// selected, resolves to null and the caller keeps the original text.
  /// Never called from the per-frame detection path — only after
  /// [update] reports an actual message change.
  Future<GuidanceResult?> maybeRewrite(GuidanceResult result) async {
    if (!_enableGroqRewrite || !AppConfig.hasGroqApiKey) return null;
    final now = DateTime.now();
    if (now.difference(_lastRewriteAt) < _rewriteCooldown) return null;
    _lastRewriteAt = now;
    final token = _rewriteToken;

    try {
      final natural = await _groq.rewriteGuidance(result.message.text).timeout(const Duration(seconds: 6));
      if (token != _rewriteToken) return null; // guidance moved on meanwhile
      final cleaned = natural.trim();
      if (cleaned.isEmpty) return null;
      return result.copyWith(displayText: cleaned, isRewritten: true);
    } catch (_) {
      return null;
    }
  }

  void reset() {
    _lastMessageId = null;
    _pendingId = null;
    _pendingSince = null;
    _shownSince = DateTime.fromMillisecondsSinceEpoch(0);
    _rewriteToken++;
  }
}
