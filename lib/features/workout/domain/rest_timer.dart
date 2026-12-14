/// A rest timer used between sets during a workout.
///
/// Defaults to 60 seconds and can be adjusted in 15-second increments. All
/// timing is injected via [now] so the class is fully unit-testable.
class RestTimer {
  RestTimer({this._duration = const Duration(minutes: 1)});

  Duration _duration;
  DateTime? _startedAt;

  /// The configured total duration.
  Duration get duration => _duration;

  /// Whether the timer is currently running.
  bool get isRunning => _startedAt != null;

  /// Whether the timer has reached zero while running, evaluated at [now].
  bool isExpiredAt(DateTime now) {
    if (_startedAt == null) return false;
    return remainingAt(now) == Duration.zero;
  }

  /// Whether the timer has reached zero while running (uses the real clock).
  bool get isExpired {
    if (_startedAt == null) return false;
    return remainingAt(DateTime.now()) == Duration.zero;
  }

  /// Remaining time as of [now]. Returns [duration] when not running.
  Duration remainingAt(DateTime now) {
    if (_startedAt == null) return _duration;
    final elapsed = now.difference(_startedAt!);
    final left = _duration - elapsed;
    return left > Duration.zero ? left : Duration.zero;
  }

  /// Start (or restart) the timer at [now].
  void start(DateTime now) => _startedAt = now;

  /// Stop the timer without counting it as completed.
  void cancel() => _startedAt = null;

  /// Adjust the duration by [deltaSeconds] and return the new duration.
  ///
  /// The minimum duration is 15 seconds. When the timer is running, the
  /// start time is preserved so [remainingAt] reflects the new duration.
  Duration adjustSeconds(int deltaSeconds) {
    final newSeconds = _duration.inSeconds + deltaSeconds;
    if (newSeconds < 15) {
      throw ArgumentError.value(
        newSeconds,
        'duration',
        'Rest timer duration must be at least 15 seconds.',
      );
    }
    _duration = Duration(seconds: newSeconds);
    return _duration;
  }

  /// Replace the duration outright (e.g. from a settings picker).
  void setDuration(Duration duration) {
    if (duration < const Duration(seconds: 15)) {
      throw ArgumentError.value(
        duration,
        'duration',
        'Rest timer duration must be at least 15 seconds.',
      );
    }
    _duration = duration;
  }
}
