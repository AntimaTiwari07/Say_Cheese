// lib/services/pose_guidance/rule_engine.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// The local rule engine required by the spec: purely arithmetic
// (comparisons/lookups against `guidance_messages.dart`'s bank), no LLM
// and no network call, so it can run every frame at 20-30 FPS. Its whole
// job is: given how far each body part is off, pick the ONE message the
// user should see right now.
import 'body_part.dart';
import 'guidance_messages.dart';
import 'pose_comparator.dart';

class GuidanceDecision {
  final GuidanceMessage message;
  final BodyPart? targetPart;
  const GuidanceDecision(this.message, this.targetPart);
}

class RuleEngine {
  const RuleEngine();

  /// Ignore deviations smaller than this — keeps the engine from firing on
  /// detector jitter and constantly flipping the on-screen message.
  static const double _noiseThreshold = 0.05;
  static const double _angleNoiseThresholdDegrees = 8;
  static const double _proximityNoiseThreshold = 0.025;

  /// Below this mean per-landmark detection confidence (0-1), individual
  /// body-part corrections are unreliable — ML Kit itself is unsure where
  /// the joints even are, so dx/dy/angle deviations computed from them are
  /// mostly noise. Rather than surface a "random correction" built on that
  /// noise, fall back to one generic, always-correct instruction. Chosen
  /// to match `PoseComparator._minVisibility` (the same bar already used
  /// to decide whether a landmark is trusted for comparison at all).
  static const double _lowConfidenceThreshold = 0.5;

  /// Picks the single most important guidance message for this frame.
  /// [overallScore] and [captureThreshold] are 0-100. [referenceProximity]
  /// / [livePoximity] are optional 0-1 "how much of the frame the subject
  /// fills" values (see `PoseFrame.proximity`) used only for the
  /// closer/farther rules. [liveConfidence] is the live frame's mean
  /// landmark visibility (0-1); when it's too low to trust a specific
  /// correction, guidance degrades gracefully to "move closer" instead of
  /// picking a body part essentially at random.
  GuidanceDecision evaluate({
    required PoseDelta delta,
    required double overallScore,
    required double captureThreshold,
    double? referenceProximity,
    double? liveProximity,
    double? liveConfidence,
  }) {
    if (overallScore >= captureThreshold) {
      return GuidanceDecision(kGuidanceById[kCaptureMessageId]!, null);
    }
    if (overallScore >= captureThreshold - 8) {
      return GuidanceDecision(kGuidanceById[kNearMatchMessageId]!, BodyPart.torso);
    }

    // A high overall score already implies the frame was trustworthy
    // enough to compute it, so this gate only applies below that band —
    // it never fights the near-match/capture states above.
    if (liveConfidence != null && liveConfidence < _lowConfidenceThreshold) {
      return GuidanceDecision(kGuidanceById[kLowConfidenceMessageId]!, BodyPart.torso);
    }

    // Framing distance takes precedence over fine body-part corrections —
    // there's no point fixing an elbow angle if the subject is about to
    // walk out of frame.
    final distanceDecision = _evaluateDistance(referenceProximity, liveProximity);
    if (distanceDecision != null) return distanceDecision;

    final candidates = <_ScoredCandidate>[];
    for (final deviation in delta.deviations) {
      final guidance = _pickMessageFor(deviation);
      if (guidance != null) {
        candidates.add(_ScoredCandidate(guidance, deviation.part, deviation.magnitude));
      }
    }

    if (candidates.isEmpty) {
      // Pose is already close enough that no single part crosses the
      // noise threshold — encourage the user to hold their position.
      return GuidanceDecision(kGuidanceById[kPolishMessageIds.first]!, null);
    }

    candidates.sort((a, b) {
      final priorityCompare = a.message.priority.compareTo(b.message.priority);
      if (priorityCompare != 0) return priorityCompare;
      return b.magnitude.compareTo(a.magnitude);
    });
    final top = candidates.first;
    return GuidanceDecision(top.message, top.part);
  }

  GuidanceDecision? _evaluateDistance(double? refProximity, double? liveProximity) {
    if (refProximity == null || liveProximity == null) return null;
    final diff = liveProximity - refProximity;
    if (diff.abs() < _proximityNoiseThreshold) return null;
    final id = diff < 0 ? 'torso_move_closer' : 'torso_move_farther';
    return GuidanceDecision(kGuidanceById[id]!, BodyPart.torso);
  }

  /// Maps one part's raw (dx, dy, dz, angle) deviation to a specific
  /// message from the bank, choosing whichever axis is most out of line
  /// for that part. Returns null if the part is within tolerance.
  GuidanceMessage? _pickMessageFor(PartDeviation d) {
    switch (d.part) {
      case BodyPart.head:
        return _axisPick(d.part, dx: d.dx, dy: d.dy, xNames: (left: 'head_tilt_left', right: 'head_tilt_right'), yNames: (up: 'head_lift_chin', down: 'head_lower_chin'));

      case BodyPart.torso:
        // dz (depth) beats a rotate/lean call when it's the dominant axis;
        // otherwise fall back to horizontal step / forward-lean by dx/dy.
        if (d.dz.abs() > _noiseThreshold && d.dz.abs() >= d.dx.abs() && d.dz.abs() >= d.dy.abs()) {
          return kGuidanceById[d.dz < 0 ? 'torso_lean_forward' : 'torso_lean_backward'];
        }
        return _axisPick(d.part, dx: d.dx, dy: d.dy, xNames: (left: 'torso_step_left', right: 'torso_step_right'), yNames: (up: 'torso_lean_forward', down: 'torso_lean_backward'));

      case BodyPart.leftShoulder:
        return _shoulderOrHip(d, up: 'l_shoulder_raise', down: 'l_shoulder_lower', forward: 'l_shoulder_forward', backward: 'l_shoulder_back');
      case BodyPart.rightShoulder:
        return _shoulderOrHip(d, up: 'r_shoulder_raise', down: 'r_shoulder_lower', forward: 'r_shoulder_forward', backward: 'r_shoulder_back');

      case BodyPart.leftHip:
        return _shoulderOrHip(d, left: 'l_hip_shift', forward: 'l_hip_forward');
      case BodyPart.rightHip:
        return _shoulderOrHip(d, right: 'r_hip_shift', forward: 'r_hip_forward');

      case BodyPart.leftElbow:
        return _bendOrPosition(d, bend: 'l_elbow_bend', straighten: 'l_elbow_straighten', tuck: 'l_elbow_tuck');
      case BodyPart.rightElbow:
        return _bendOrPosition(d, bend: 'r_elbow_bend', straighten: 'r_elbow_straighten', tuck: 'r_elbow_tuck');

      case BodyPart.leftWrist:
        return _axisPick(d.part, dx: d.dx, dy: d.dy, xNames: (left: 'l_wrist_extend', right: 'l_wrist_in'), yNames: (up: 'l_wrist_raise', down: 'l_wrist_lower'));
      case BodyPart.rightWrist:
        return _axisPick(d.part, dx: d.dx, dy: d.dy, xNames: (left: 'r_wrist_in', right: 'r_wrist_extend'), yNames: (up: 'r_wrist_raise', down: 'r_wrist_lower'));

      case BodyPart.leftKnee:
        return _bendOrPosition(d, bend: 'l_knee_bend', straighten: 'l_knee_straighten');
      case BodyPart.rightKnee:
        return _bendOrPosition(d, bend: 'r_knee_bend', straighten: 'r_knee_straighten');

      case BodyPart.leftAnkle:
        return d.dx.abs() > _noiseThreshold ? kGuidanceById['l_ankle_shift'] : null;
      case BodyPart.rightAnkle:
        return d.dx.abs() > _noiseThreshold ? kGuidanceById['r_ankle_shift'] : null;
    }
  }

  GuidanceMessage? _axisPick(
    BodyPart part, {
    required double dx,
    required double dy,
    required ({String left, String right}) xNames,
    required ({String up, String down}) yNames,
  }) {
    final useX = dx.abs() >= dy.abs();
    if (useX) {
      if (dx.abs() < _noiseThreshold) return null;
      return kGuidanceById[dx < 0 ? xNames.left : xNames.right];
    }
    if (dy.abs() < _noiseThreshold) return null;
    return kGuidanceById[dy < 0 ? yNames.up : yNames.down];
  }

  GuidanceMessage? _shoulderOrHip(
    PartDeviation d, {
    String? up,
    String? down,
    String? left,
    String? right,
    String? forward,
    String? backward,
  }) {
    final magnitudes = <String, double>{
      if (up != null) up: -d.dy,
      if (down != null) down: d.dy,
      if (left != null) left: -d.dx,
      if (right != null) right: d.dx,
      if (forward != null) forward: -d.dz,
      if (backward != null) backward: d.dz,
    };
    if (magnitudes.isEmpty) return null;
    final best = magnitudes.entries.reduce((a, b) => a.value >= b.value ? a : b);
    if (best.value < _noiseThreshold) return null;
    return kGuidanceById[best.key];
  }

  GuidanceMessage? _bendOrPosition(
    PartDeviation d, {
    required String bend,
    required String straighten,
    String? tuck,
  }) {
    final angleDiff = d.angleDiffDegrees;
    if (angleDiff != null && angleDiff.abs() >= _angleNoiseThresholdDegrees) {
      return kGuidanceById[angleDiff < 0 ? straighten : bend];
    }
    if (tuck != null && d.dx.abs() > _noiseThreshold) {
      return kGuidanceById[tuck];
    }
    return null;
  }
}

class _ScoredCandidate {
  final GuidanceMessage message;
  final BodyPart part;
  final double magnitude;
  const _ScoredCandidate(this.message, this.part, this.magnitude);
}
