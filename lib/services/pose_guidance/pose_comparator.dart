// lib/services/pose_guidance/pose_comparator.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Pure geometry: given a reference PoseFrame and a live PoseFrame (both
// already normalized by PoseDetectorService), works out how each body
// part differs — a directional (dx, dy) offset plus, where applicable, a
// joint-angle difference. Knows nothing about scoring or wording; that's
// SimilarityCalculator's and RuleEngine's job respectively (single
// responsibility, so each layer can be tested/tuned independently).
import 'dart:math';
import 'body_part.dart';
import 'pose_frame.dart';

/// Raw geometric deviation of one body part between reference and live
/// pose. `dx`/`dy` are in normalized (shoulder-width) units; positive dx
/// means the live landmark sits to the right of the reference, positive dy
/// means below.
class PartDeviation {
  final BodyPart part;
  final double dx;
  final double dy;

  /// Depth offset (ML Kit's z, normalized like x/y) — positive means the
  /// live landmark sits farther from the camera than the reference.
  /// Noisier than dx/dy, so only used as a tie-breaker for forward/back
  /// guidance, never for the overall similarity score.
  final double dz;
  final double magnitude;

  /// Difference between live and reference joint angle in degrees, when
  /// this part has an associated angle (elbows/shoulders/hips/knees).
  /// Positive means the live joint is more extended (larger angle) than
  /// the reference.
  final double? angleDiffDegrees;

  const PartDeviation({
    required this.part,
    required this.dx,
    required this.dy,
    this.dz = 0,
    required this.magnitude,
    this.angleDiffDegrees,
  });
}

/// Full comparison output for one live frame against the loaded reference.
class PoseDelta {
  final List<PartDeviation> deviations;
  final Map<String, double> landmarkDiffs; // joint name -> normalized distance
  final Map<String, double> angleDiffs; // angle joint name -> abs degree diff

  const PoseDelta({
    required this.deviations,
    required this.landmarkDiffs,
    required this.angleDiffs,
  });

  /// Deviations sorted by how far off they are, largest first — the input
  /// to the rule engine's priority selection.
  List<PartDeviation> get sortedByMagnitude =>
      [...deviations]..sort((a, b) => b.magnitude.compareTo(a.magnitude));
}

/// Maps each scored body part to the landmark(s) that represent it and,
/// where relevant, the angle-joint name that tracks its bend.
class _PartMapping {
  final BodyPart part;
  final List<String> landmarks;
  final String? angleJoint;
  const _PartMapping(this.part, this.landmarks, {this.angleJoint});
}

const List<_PartMapping> _kPartMappings = [
  _PartMapping(BodyPart.head, [PoseJoint.nose]),
  _PartMapping(BodyPart.leftShoulder, [PoseJoint.leftShoulder], angleJoint: AngleJoint.leftShoulder),
  _PartMapping(BodyPart.rightShoulder, [PoseJoint.rightShoulder], angleJoint: AngleJoint.rightShoulder),
  _PartMapping(BodyPart.leftElbow, [PoseJoint.leftElbow], angleJoint: AngleJoint.leftElbow),
  _PartMapping(BodyPart.rightElbow, [PoseJoint.rightElbow], angleJoint: AngleJoint.rightElbow),
  _PartMapping(BodyPart.leftWrist, [PoseJoint.leftWrist]),
  _PartMapping(BodyPart.rightWrist, [PoseJoint.rightWrist]),
  _PartMapping(BodyPart.leftHip, [PoseJoint.leftHip], angleJoint: AngleJoint.leftHip),
  _PartMapping(BodyPart.rightHip, [PoseJoint.rightHip], angleJoint: AngleJoint.rightHip),
  _PartMapping(BodyPart.leftKnee, [PoseJoint.leftKnee], angleJoint: AngleJoint.leftKnee),
  _PartMapping(BodyPart.rightKnee, [PoseJoint.rightKnee], angleJoint: AngleJoint.rightKnee),
  _PartMapping(BodyPart.leftAnkle, [PoseJoint.leftAnkle]),
  _PartMapping(BodyPart.rightAnkle, [PoseJoint.rightAnkle]),
  _PartMapping(BodyPart.torso, [PoseJoint.leftShoulder, PoseJoint.rightShoulder, PoseJoint.leftHip, PoseJoint.rightHip]),
];

class PoseComparator {
  const PoseComparator();

  /// Minimum ML Kit confidence for a landmark to be trusted on either side
  /// of the comparison — mirrors PoseService's 0.5 visibility gate.
  static const double _minVisibility = 0.5;

  PoseDelta compare(PoseFrame reference, PoseFrame live) {
    final deviations = <PartDeviation>[];
    final landmarkDiffs = <String, double>{};
    final angleDiffs = <String, double>{};

    for (final mapping in _kPartMappings) {
      double sumDx = 0, sumDy = 0, sumDz = 0;
      int count = 0;
      for (final joint in mapping.landmarks) {
        final ref = reference[joint];
        final cur = live[joint];
        if (ref == null || cur == null) continue;
        if (ref.visibility < _minVisibility || cur.visibility < _minVisibility) continue;
        final dx = cur.x - ref.x;
        final dy = cur.y - ref.y;
        sumDx += dx;
        sumDy += dy;
        sumDz += cur.z - ref.z;
        count++;
        landmarkDiffs[joint] = sqrt(dx * dx + dy * dy);
      }
      if (count == 0) continue;
      final avgDx = sumDx / count;
      final avgDy = sumDy / count;
      final avgDz = sumDz / count;

      double? angleDiff;
      if (mapping.angleJoint != null) {
        final refAngle = reference.angles[mapping.angleJoint];
        final curAngle = live.angles[mapping.angleJoint];
        if (refAngle != null && curAngle != null) {
          angleDiff = curAngle - refAngle;
          angleDiffs[mapping.angleJoint!] = angleDiff.abs();
        }
      }

      // Magnitude blends positional offset with angle error (normalized
      // to comparable scales) so a part that's angled wrong but roughly
      // in the right place still surfaces as a deviation.
      final positionalMagnitude = sqrt(avgDx * avgDx + avgDy * avgDy);
      final angleMagnitude = angleDiff == null ? 0.0 : (angleDiff.abs() / 90.0);
      final magnitude = max(positionalMagnitude, angleMagnitude);

      deviations.add(PartDeviation(
        part: mapping.part,
        dx: avgDx,
        dy: avgDy,
        dz: avgDz,
        magnitude: magnitude,
        angleDiffDegrees: angleDiff,
      ));
    }

    return PoseDelta(deviations: deviations, landmarkDiffs: landmarkDiffs, angleDiffs: angleDiffs);
  }
}
