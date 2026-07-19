// lib/models/capture_sequence.dart
//
// NEW FILE. A CaptureSequence is the resolved, ready-to-execute plan for a
// multi-photo voice command ("click my 5 photos"). Building it as its own
// tiny immutable value type (rather than passing loose ints around) keeps
// VoiceCaptureController's execution loop simple and gives one place to
// unit-test "did we parse N/timer/interval correctly" separately from
// "did we actually drive the camera correctly".
import 'camera_command.dart';

class CaptureSequence {
  /// Total number of photos to take. Always >= 1.
  final int total;

  /// Self-timer countdown (seconds) applied once, before the first shot —
  /// this is what "respect selected timer" means: the user's chosen/spoken
  /// delay still applies, it just isn't repeated before every single shot
  /// in a burst (matching the app's existing Pro Timer "burst" behavior).
  final int leadDelaySeconds;

  /// Gap (seconds) between the end of one shot and the start of the next.
  /// 0 means back-to-back, limited only by how fast the camera can shoot.
  final int intervalSeconds;

  const CaptureSequence({
    required this.total,
    required this.leadDelaySeconds,
    required this.intervalSeconds,
  });

  /// Builds a sequence from a parsed [CameraCommand], filling in any gaps
  /// the command didn't specify from the app's current defaults so a bare
  /// "click 5 photos" still respects the user's selected timer/interval
  /// settings without them having to say it every time.
  factory CaptureSequence.fromCommand(
    CameraCommand command, {
    required int defaultTimerSeconds,
    required int defaultIntervalSeconds,
  }) {
    return CaptureSequence(
      total: command.resolvedCount,
      leadDelaySeconds: command.delaySeconds ?? defaultTimerSeconds,
      intervalSeconds: (command.intervalSeconds ?? defaultIntervalSeconds).clamp(0, 30),
    );
  }

  @override
  String toString() =>
      'CaptureSequence(total: $total, leadDelay: ${leadDelaySeconds}s, interval: ${intervalSeconds}s)';
}
