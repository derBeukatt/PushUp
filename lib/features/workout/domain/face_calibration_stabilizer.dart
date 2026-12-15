import 'dart:ui';

/// Guidance state while the user is aligning their face for calibration.
enum FaceCalibrationGuidance {
  /// No reliable face has been detected yet.
  waitingForFace,

  /// A face is visible, but it is outside the central calibration area.
  moveToCenter,

  /// Face is centered and being held steady for the full hold duration.
  holdStill,

  /// Face has stayed centered and steady long enough to calibrate.
  ready,
}

/// Requires a centered, steady face for a short hold before calibration can
/// complete.
///
/// Calibration used to finish after a quick second of any face position,
/// so a drifting or edge-clipped face could become the baseline. This gate
/// only counts time while the face center stays inside the central region
/// and its position/area stay within tight movement tolerances. Any sudden
/// motion, gradual drift, or leaving the center restarts the hold.
class FaceCalibrationStabilizer {
  FaceCalibrationStabilizer({
    this.holdDuration = const Duration(seconds: 2),
    this.maxCenterOffsetX = 0.20,
    this.maxCenterOffsetY = 0.24,
    this.maxAnchorDriftX = 0.07,
    this.maxAnchorDriftY = 0.09,
    this.maxFrameJitterX = 0.04,
    this.maxFrameJitterY = 0.05,
    this.maxAnchorMetricVariation = 0.18,
    this.maxFrameMetricJitter = 0.10,
  });

  /// How long the face must remain centered and steady.
  final Duration holdDuration;

  /// Allowed horizontal distance from the frame center (fraction of width).
  final double maxCenterOffsetX;

  /// Allowed vertical distance from the frame center (fraction of height).
  final double maxCenterOffsetY;

  /// Total allowed horizontal drift from the position where the hold began.
  final double maxAnchorDriftX;

  /// Total allowed vertical drift from the position where the hold began.
  final double maxAnchorDriftY;

  /// Maximum horizontal movement between consecutive accepted frames.
  final double maxFrameJitterX;

  /// Maximum vertical movement between consecutive accepted frames.
  final double maxFrameJitterY;

  /// Maximum total relative change in face area during the hold.
  final double maxAnchorMetricVariation;

  /// Maximum relative change in face area between consecutive frames.
  final double maxFrameMetricJitter;

  FaceCalibrationGuidance _guidance = FaceCalibrationGuidance.waitingForFace;
  double _progress = 0;
  bool _stableFrame = false;
  DateTime? _holdStartedAt;
  Offset? _anchorCenter;
  double? _anchorMetric;
  Offset? _lastCenter;
  double? _lastMetric;

  FaceCalibrationGuidance get guidance => _guidance;

  /// Normalized 0..1 hold progress.
  double get progress => _progress;

  /// Whether the face is currently inside the central calibration area.
  bool get isCentered =>
      _guidance == FaceCalibrationGuidance.holdStill ||
      _guidance == FaceCalibrationGuidance.ready;

  /// Whether this particular frame passed the stability checks.
  ///
  /// False on the frame a new hold starts (and on jitter/off-center frames),
  /// so the rep detector discards calibration samples from unstable frames.
  bool get isStableFrame => _stableFrame;

  /// Feed one frame while calibration is pending and return updated guidance.
  FaceCalibrationGuidance update({
    required Offset? center,
    required double? metric,
    required DateTime now,
  }) {
    if (center == null ||
        metric == null ||
        !metric.isFinite ||
        metric <= 0 ||
        !center.dx.isFinite ||
        !center.dy.isFinite) {
      _resetHold();
      _guidance = FaceCalibrationGuidance.waitingForFace;
      return _guidance;
    }

    final centered =
        (center.dx - 0.5).abs() <= maxCenterOffsetX &&
        (center.dy - 0.5).abs() <= maxCenterOffsetY;
    if (!centered) {
      _resetHold();
      _guidance = FaceCalibrationGuidance.moveToCenter;
      return _guidance;
    }

    if (_holdStartedAt == null) {
      _startHold(center, metric, now);
      _guidance = FaceCalibrationGuidance.holdStill;
      return _guidance;
    }

    final anchor = _anchorCenter!;
    final anchorMetric = _anchorMetric!;
    final lastCenter = _lastCenter!;
    final lastMetric = _lastMetric!;
    final anchorDriftTooLarge =
        (center.dx - anchor.dx).abs() > maxAnchorDriftX ||
        (center.dy - anchor.dy).abs() > maxAnchorDriftY;
    final frameMoved =
        (center.dx - lastCenter.dx).abs() > maxFrameJitterX ||
        (center.dy - lastCenter.dy).abs() > maxFrameJitterY;
    final metricDriftTooLarge =
        (metric - anchorMetric).abs() / anchorMetric > maxAnchorMetricVariation;
    final metricJumped =
        (metric - lastMetric).abs() / anchorMetric > maxFrameMetricJitter;

    if (anchorDriftTooLarge ||
        frameMoved ||
        metricDriftTooLarge ||
        metricJumped) {
      _startHold(center, metric, now);
      _guidance = FaceCalibrationGuidance.holdStill;
      return _guidance;
    }

    _lastCenter = center;
    _lastMetric = metric;
    _stableFrame = true;

    final elapsed = now.difference(_holdStartedAt!);
    if (elapsed >= holdDuration) {
      _progress = 1;
      _guidance = FaceCalibrationGuidance.ready;
    } else {
      final totalMicros = holdDuration.inMicroseconds;
      _progress = totalMicros <= 0
          ? 1
          : (elapsed.inMicroseconds / totalMicros).clamp(0.0, 1.0);
      _guidance = FaceCalibrationGuidance.holdStill;
    }
    return _guidance;
  }

  void _startHold(Offset center, double metric, DateTime now) {
    _holdStartedAt = now;
    _anchorCenter = center;
    _anchorMetric = metric;
    _lastCenter = center;
    _lastMetric = metric;
    _progress = 0;
    _stableFrame = false;
  }

  void _resetHold() {
    _holdStartedAt = null;
    _anchorCenter = null;
    _anchorMetric = null;
    _lastCenter = null;
    _lastMetric = null;
    _progress = 0;
    _stableFrame = false;
  }

  /// Forget any in-progress hold.
  void reset() {
    _resetHold();
    _guidance = FaceCalibrationGuidance.waitingForFace;
  }
}
