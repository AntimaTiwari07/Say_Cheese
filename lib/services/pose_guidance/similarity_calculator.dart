// lib/services/pose_guidance/similarity_calculator.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Turns the raw geometry from PoseComparator into scores. Mirrors the
// weighting already used by PoseService's existing body-pose matcher
// (20% landmark position, 80% joint angle — angles are far more robust to
// framing/distance differences), so the two pose pipelines in this app
// agree on what "similarity" means even though they're independent code
// paths.
import 'dart:math';
import 'body_part.dart';
import 'pose_comparator.dart';

class SimilarityResult {
  /// 0-100 overall match against the reference pose.
  final double overallScore;

  /// 0-100 score per body part — lower means "needs correcting".
  final Map<BodyPart, double> partScores;

  const SimilarityResult({required this.overallScore, required this.partScores});
}

class SimilarityCalculator {
  const SimilarityCalculator();

  SimilarityResult calculate(PoseDelta delta) {
    final landmarkScore = _averageScore(
      delta.landmarkDiffs.values.map((d) => max(0.0, 100 - d * 100)),
    );
    final angleScore = _averageScore(
      delta.angleDiffs.values.map((d) => max(0.0, 100 - d)),
    );

    // Same 0.2 / 0.8 landmark/angle weighting as PoseService.
    final overall = delta.angleDiffs.isEmpty
        ? landmarkScore
        : (landmarkScore * 0.2 + angleScore * 0.8);

    final partScores = <BodyPart, double>{};
    for (final deviation in delta.deviations) {
      // Positional magnitude is in shoulder-width units; ~0.35 units off
      // is treated as "fully wrong" (0%) purely to give a bounded 0-100
      // scale for the UI's per-part chips — this does not affect
      // auto-capture, which always uses `overallScore` above.
      final positional = (1 - (deviation.dx.abs() + deviation.dy.abs()) / 0.35).clamp(0.0, 1.0);
      final angular = deviation.angleDiffDegrees == null
          ? 1.0
          : (1 - deviation.angleDiffDegrees!.abs() / 60.0).clamp(0.0, 1.0);
      final blended = deviation.angleDiffDegrees == null ? positional : min(positional, angular);
      partScores[deviation.part] = blended * 100;
    }

    return SimilarityResult(overallScore: overall.clamp(0.0, 100.0), partScores: partScores);
  }

  double _averageScore(Iterable<double> scores) {
    if (scores.isEmpty) return 0;
    return scores.reduce((a, b) => a + b) / scores.length;
  }
}
