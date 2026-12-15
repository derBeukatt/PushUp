/// Elapsed workout timer that can be paused and resumed while a session runs.
///
/// Elapsed time is accumulated only while the timer is running. All timing is
/// injected via [DateTime] arguments so the behavior is deterministic in
/// tests and can be synchronized with the rest timer.
class WorkoutTimer {
  WorkoutTimer();

  Duration _elapsed = Duration.zero;
  DateTime? _runningSince;
  bool _started = false;

  /// Whether the timer has been started at least once.
  bool get isStarted => _started;

  /// Whether the timer is actively counting up.
  bool get isRunning => _runningSince != null;

  /// Whether the timer was started and is currently paused.
  bool get isPaused => _started && _runningSince == null;

  /// Start or restart the timer from zero at [now].
  void start(DateTime now) {
    _elapsed = Duration.zero;
    _runningSince = now;
    _started = true;
  }

  /// Elapsed active time as of [now].
  Duration elapsedAt(DateTime now) {
    if (!_started) return Duration.zero;
    final runningSince = _runningSince;
    if (runningSince == null) return _elapsed;
    final delta = now.difference(runningSince);
    if (delta.isNegative) return _elapsed;
    return _elapsed + delta;
  }

  /// Pause the timer at [now], freezing the elapsed value.
  void pause(DateTime now) {
    final runningSince = _runningSince;
    if (runningSince == null) return;
    final delta = now.difference(runningSince);
    if (!delta.isNegative) {
      _elapsed += delta;
    }
    _runningSince = null;
  }

  /// Resume a paused timer at [now]. Does nothing if already running or not
  /// started.
  void resume(DateTime now) {
    if (!_started || _runningSince != null) return;
    _runningSince = now;
  }

  /// Reset the timer to its initial, not-started state.
  void reset() {
    _elapsed = Duration.zero;
    _runningSince = null;
    _started = false;
  }
}
