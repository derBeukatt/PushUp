import 'dart:math' as math;

/// Tracks device orientation and rotation so face-size changes caused by
/// tilting or moving the phone can be ignored instead of counted as reps.
///
/// The stabilizer keeps a smoothed gravity vector from the accelerometer and
/// compares it with the orientation captured during calibration. It also
/// watches the gyroscope for active rotation. If the device deviates from the
/// calibrated orientation by more than [maxTiltDegrees], or rotates faster
/// than [maxAngularSpeed], the current frame is considered unstable.
class DeviceTiltStabilizer {
  DeviceTiltStabilizer({
    this.maxTiltDegrees = 5.0,
    this.maxAngularSpeed = 0.35,
    this.smoothing = 0.35,
    this.baselineSmoothing = 0.15,
    this.gyroStaleAfter = const Duration(milliseconds: 300),
  });

  /// Maximum allowed orientation change relative to the calibrated baseline.
  final double maxTiltDegrees;

  /// Maximum allowed rotation speed in radians per second.
  final double maxAngularSpeed;

  /// Low-pass factor for incoming accelerometer samples (0..1).
  final double smoothing;

  /// Low-pass factor used while averaging the baseline orientation.
  final double baselineSmoothing;

  /// How long a gyroscope sample is considered recent.
  final Duration gyroStaleAfter;

  double _x = 0;
  double _y = 0;
  double _z = 0;
  bool _hasAccelerometer = false;

  double _baseX = 0;
  double _baseY = 0;
  double _baseZ = 1;
  bool _hasBaseline = false;

  double _angularSpeed = 0;
  DateTime? _lastGyroAt;

  bool get hasAccelerometer => _hasAccelerometer;
  bool get hasBaseline => _hasBaseline;

  /// Feed one accelerometer sample (m/s², including gravity).
  void addAccelerometer({
    required double x,
    required double y,
    required double z,
  }) {
    if (!_hasAccelerometer) {
      _x = x;
      _y = y;
      _z = z;
      _hasAccelerometer = true;
      return;
    }
    _x += (x - _x) * smoothing;
    _y += (y - _y) * smoothing;
    _z += (z - _z) * smoothing;
  }

  /// Feed one gyroscope sample (rad/s).
  void addGyroscope({
    required double x,
    required double y,
    required double z,
    required DateTime now,
  }) {
    _angularSpeed = math.sqrt(x * x + y * y + z * z);
    _lastGyroAt = now;
  }

  /// Incorporate the current orientation into the "device upright" baseline.
  ///
  /// Called repeatedly while the rep detector calibrates (phone stationary at
  /// the top position) so sensor noise averages out, then frozen once
  /// calibration finishes.
  void captureBaseline() {
    if (!_hasAccelerometer) return;
    final norm = _length(_x, _y, _z);
    if (norm < 1e-6) return;
    final ux = _x / norm;
    final uy = _y / norm;
    final uz = _z / norm;
    if (!_hasBaseline) {
      _baseX = ux;
      _baseY = uy;
      _baseZ = uz;
      _hasBaseline = true;
      return;
    }
    final bx = _baseX + (ux - _baseX) * baselineSmoothing;
    final by = _baseY + (uy - _baseY) * baselineSmoothing;
    final bz = _baseZ + (uz - _baseZ) * baselineSmoothing;
    final baseNorm = _length(bx, by, bz);
    if (baseNorm < 1e-6) return;
    _baseX = bx / baseNorm;
    _baseY = by / baseNorm;
    _baseZ = bz / baseNorm;
  }

  /// Current tilt away from the calibrated orientation, in degrees.
  double get tiltDegrees {
    if (!_hasAccelerometer || !_hasBaseline) return 0;
    final norm = _length(_x, _y, _z);
    if (norm < 1e-6) return 0;
    final dot =
        ((_x / norm) * _baseX + (_y / norm) * _baseY + (_z / norm) * _baseZ)
            .clamp(-1.0, 1.0);
    return math.acos(dot) * 180 / math.pi;
  }

  /// Whether the device is steady enough to trust the face-size metric.
  ///
  /// Returns true when no sensor data is available so devices without
  /// accelerometer/gyroscope support still count reps normally.
  bool isStable(DateTime now) {
    if (!_hasAccelerometer) return true;
    if (_hasBaseline && tiltDegrees > maxTiltDegrees) return false;
    final lastGyroAt = _lastGyroAt;
    if (lastGyroAt != null &&
        now.difference(lastGyroAt).abs() <= gyroStaleAfter &&
        _angularSpeed > maxAngularSpeed) {
      return false;
    }
    return true;
  }

  /// Forget the calibrated orientation (e.g. after recalibration).
  void resetBaseline() {
    _hasBaseline = false;
  }

  /// Clear all sensor state, e.g. at the start/end of a session.
  void reset() {
    _x = 0;
    _y = 0;
    _z = 0;
    _hasAccelerometer = false;
    _baseX = 0;
    _baseY = 0;
    _baseZ = 1;
    _hasBaseline = false;
    _angularSpeed = 0;
    _lastGyroAt = null;
  }

  static double _length(double x, double y, double z) =>
      math.sqrt(x * x + y * y + z * z);
}
