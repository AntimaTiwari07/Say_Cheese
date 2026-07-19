// lib/services/pose_guidance/auto_capture_controller.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Decides WHEN to fire the shutter automatically: the similarity score
// must stay at/above the configured threshold for a short sustained
// window (not just one lucky frame) before triggering, and then goes into
// a cooldown so a single match can't fire the callback twice. Knows
// nothing about cameras, ML, or UI — just a small state machine over a
// stream of scores, so it's trivial to unit test in isolation.
class AutoCaptureController {
  AutoCaptureController({
    this.threshold = 90,
    this.sustainDuration = const Duration(milliseconds: 500),
    this.cooldown = const Duration(seconds: 2),
  });

  /// 0-100 overall similarity score required to trigger a capture.
  double threshold;

  /// How long the score must stay at/above [threshold] before capture
  /// fires — filters out a single noisy high-scoring frame.
  final Duration sustainDuration;

  /// Minimum gap between two triggers, so one sustained match can't fire
  /// the capture callback repeatedly while the caller is busy taking the
  /// photo.
  final Duration cooldown;

  DateTime? _aboveThresholdSince;
  DateTime _lastTriggerAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _armed = true;

  /// Feeds one new score in. Returns true exactly once per sustained
  /// match (the caller should capture immediately when this returns
  /// true). Safe to call every frame.
  bool feedScore(double score, {DateTime? now}) {
    final time = now ?? DateTime.now();
    if (!_armed) return false;

    if (score < threshold) {
      _aboveThresholdSince = null;
      return false;
    }
    _aboveThresholdSince ??= time;

    if (time.difference(_lastTriggerAt) < cooldown) return false;
    if (time.difference(_aboveThresholdSince!) < sustainDuration) return false;

    _lastTriggerAt = time;
    _aboveThresholdSince = null;
    _armed = false; // caller must re-arm for the next pose
    return true;
  }

  /// Call after handling a trigger (or when moving to a new reference
  /// pose) to allow another capture.
  void rearm() {
    _armed = true;
    _aboveThresholdSince = null;
  }

  void reset() {
    _aboveThresholdSince = null;
    _lastTriggerAt = DateTime.fromMillisecondsSinceEpoch(0);
    _armed = true;
  }
}
