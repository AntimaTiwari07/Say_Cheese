// lib/services/pose_guidance/pose_smoothing.dart
//
// NEW FILE — part of the AI Pose Guidance module.
//
// Root-cause fix for "overlay fluctuates / suggestions change every
// frame": raw ML Kit pose landmarks are noisy from one frame to the next
// (a few pixels of jitter on every joint, even when the subject is
// perfectly still), and that noise was flowing straight into
// PoseComparator -> RuleEngine every frame, which is what produced the
// flickering guidance text and jumpy score ring.
//
// A One Euro Filter (Casiez, Roussel, Vogel 2012 — the standard choice
// for exactly this "smooth a live landmark stream with low lag" problem,
// used by MediaPipe's own solutions) is applied per-coordinate, per-joint
// before anything downstream ever sees the frame. It adapts its own
// smoothing strength to the signal's speed: near-motionless (typical
// "holding a pose") gets heavily smoothed (kills jitter), fast motion
// (getting into position) is barely smoothed at all (kills lag).
import 'dart:math' as math;
import 'pose_frame.dart';

/// One Euro Filter for a single scalar signal.
/// See: https://cristal.univ-lille.fr/~casiez/1euro/
class OneEuroFilter {
  OneEuroFilter({
    this.minCutoff = 1.2,
    this.beta = 0.02,
    this.dCutoff = 1.0,
  });

  /// Baseline smoothing strength when the signal is still. Lower = smoother
  /// but laggier.
  final double minCutoff;

  /// How much speed increases the cutoff (i.e. how quickly the filter lets
  /// go of smoothing when the signal starts moving fast). Higher = less lag
  /// on fast movement but more jitter tolerated during it.
  final double beta;

  /// Cutoff for smoothing the derivative (speed) estimate itself.
  final double dCutoff;

  double? _xPrev;
  double? _dxPrev;
  double? _tPrev;

  double _alpha(double cutoff, double dt) {
    final tau = 1.0 / (2 * math.pi * cutoff);
    return 1.0 / (1.0 + tau / dt);
  }

  double _lerp(double alpha, double x, double xPrev) => alpha * x + (1 - alpha) * xPrev;

  /// Filters one new sample at time [tSeconds]. [tSeconds] must be
  /// monotonically non-decreasing across calls (use seconds-since-epoch or
  /// any consistently-increasing clock).
  double filter(double x, double tSeconds) {
    if (_tPrev == null) {
      _tPrev = tSeconds;
      _xPrev = x;
      _dxPrev = 0;
      return x;
    }
    var dt = tSeconds - _tPrev!;
    if (dt <= 0) dt = 1 / 60; // guard against non-monotonic/duplicate timestamps
    _tPrev = tSeconds;

    final dx = (x - _xPrev!) / dt;
    final edx = _lerp(_alpha(dCutoff, dt), dx, _dxPrev ?? dx);
    _dxPrev = edx;

    final cutoff = minCutoff + beta * edx.abs();
    final xFiltered = _lerp(_alpha(cutoff, dt), x, _xPrev!);
    _xPrev = xFiltered;
    return xFiltered;
  }

  void reset() {
    _tPrev = null;
    _xPrev = null;
    _dxPrev = null;
  }
}

class _JointFilters {
  final OneEuroFilter x = OneEuroFilter();
  final OneEuroFilter y = OneEuroFilter();
  final OneEuroFilter z = OneEuroFilter(minCutoff: 0.8, beta: 0.01); // z is noisier; smooth harder
}

/// Applies a One Euro Filter to every joint's (x, y, z) and every derived
/// angle across the live-frame stream, so downstream comparison/rule logic
/// always sees a temporally-stable pose instead of raw per-frame jitter.
///
/// Stateful and per-session: create one instance per live-guidance session
/// (the controller owns exactly one) and call [reset] whenever continuity
/// is intentionally broken (new reference pose armed, guidance paused/
/// resumed, or a gap between frames large enough that smoothing across it
/// would just introduce lag instead of removing noise).
class PoseSmoother {
  final Map<String, _JointFilters> _joints = {};
  final Map<String, OneEuroFilter> _angles = {};
  final OneEuroFilter _proximity = OneEuroFilter(minCutoff: 0.8, beta: 0.01);
  DateTime? _lastSampleAt;

  /// If the gap since the previous frame exceeds this, filters are reset
  /// instead of smoothing across the discontinuity (e.g. subject briefly
  /// left frame, detector stalled, app was backgrounded).
  static const Duration _maxContinuityGap = Duration(milliseconds: 750);

  PoseFrame smooth(PoseFrame raw) {
    final now = raw.capturedAt;
    final last = _lastSampleAt;
    if (last != null && now.difference(last) > _maxContinuityGap) {
      reset();
    }
    _lastSampleAt = now;
    final tSeconds = now.millisecondsSinceEpoch / 1000.0;

    final smoothedLandmarks = <String, LandmarkPoint>{};
    raw.landmarks.forEach((joint, point) {
      final filters = _joints.putIfAbsent(joint, () => _JointFilters());
      smoothedLandmarks[joint] = LandmarkPoint(
        x: filters.x.filter(point.x, tSeconds),
        y: filters.y.filter(point.y, tSeconds),
        z: filters.z.filter(point.z, tSeconds),
        // Visibility is a confidence signal, not a position — smoothing it
        // would mask genuine drop-outs, so it's passed through unfiltered.
        visibility: point.visibility,
      );
    });

    final smoothedAngles = <String, double>{};
    raw.angles.forEach((name, value) {
      final filter = _angles.putIfAbsent(name, () => OneEuroFilter());
      smoothedAngles[name] = filter.filter(value, tSeconds);
    });

    final proximity = raw.proximity == null ? null : _proximity.filter(raw.proximity!, tSeconds);

    return PoseFrame(
      landmarks: smoothedLandmarks,
      angles: smoothedAngles,
      proximity: proximity,
      capturedAt: raw.capturedAt,
    );
  }

  void reset() {
    _joints.clear();
    _angles.clear();
    _proximity.reset();
    _lastSampleAt = null;
  }
}
