import 'dart:ui';

/// Tracks the calibrated face position so rep detection ignores detections
/// whose face has drifted toward a frame edge.
///
/// Moving the face to an edge changes the apparent bounding box because of
/// clipping and lens distortion. A push-up should mainly change face distance,
/// not translate the face far across the frame.
class FacePositionStabilizer {
  FacePositionStabilizer({
    this.maxOffsetXFraction = 0.18,
    this.maxOffsetYFraction = 0.22,
    this.baselineSmoothing = 0.15,
  });

  /// Maximum allowed horizontal drift from the calibrated face center, as a
  /// fraction of the frame width.
  final double maxOffsetXFraction;

  /// Maximum allowed vertical drift from the calibrated face center, as a
  /// fraction of the frame height.
  final double maxOffsetYFraction;

  /// Low-pass factor used to average center samples during calibration.
  final double baselineSmoothing;

  Offset? _anchor;
  bool _locked = false;

  bool get hasAnchor => _anchor != null;

  /// Add a normalized face-center sample while calibration is in progress.
  void addCalibrationSample(Offset normalizedCenter) {
    if (_locked) return;
    final anchor = _anchor;
    if (anchor == null) {
      _anchor = normalizedCenter;
      return;
    }
    _anchor = Offset(
      anchor.dx + (normalizedCenter.dx - anchor.dx) * baselineSmoothing,
      anchor.dy + (normalizedCenter.dy - anchor.dy) * baselineSmoothing,
    );
  }

  /// Freeze the calibrated center once calibration has completed.
  void lock() {
    _locked = true;
  }

  /// Whether [normalizedCenter] is still close enough to the calibrated
  /// position to be trusted for rep counting.
  bool isAligned(Offset normalizedCenter) {
    final anchor = _anchor;
    if (anchor == null) return true;
    return (normalizedCenter.dx - anchor.dx).abs() <= maxOffsetXFraction &&
        (normalizedCenter.dy - anchor.dy).abs() <= maxOffsetYFraction;
  }

  void reset() {
    _anchor = null;
    _locked = false;
  }
}
