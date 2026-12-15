/// Lightweight rolling-median smoothing for noisy face-area readings.
///
/// Face detection boxes jitter between frames and occasionally jump for a
/// frame due to motion blur. Feeding those raw values into the rep detector
/// can randomly cross the down/up thresholds. A short median window removes
/// single-frame spikes while following real push-up movement closely, without
/// requiring the user to hold perfectly still.
class FaceMetricSmoother {
  FaceMetricSmoother({this.windowSize = 3})
    : assert(windowSize >= 1 && windowSize.isOdd, 'windowSize must be odd');

  /// Number of recent readings kept for the median.
  final int windowSize;

  final List<double> _recent = [];

  /// Feed one face-area reading and return the smoothed value.
  double add(double metric) {
    _recent.add(metric);
    if (_recent.length > windowSize) {
      _recent.removeAt(0);
    }
    final sorted = [..._recent]..sort();
    final middle = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[middle];
    return (sorted[middle - 1] + sorted[middle]) / 2;
  }

  /// Forget recent readings (e.g. after the face leaves the frame).
  void reset() => _recent.clear();
}
