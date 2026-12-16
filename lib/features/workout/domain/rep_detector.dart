/// How strictly the rep detector validates a push-up cycle.
///
/// A stricter setting requires a larger face-distance change and a longer
/// down phase before a repetition is counted.
enum RepSensitivity { easy, normal, strict }

/// Configuration for one sensitivity preset.
class _RepSensitivityConfig {
  const _RepSensitivityConfig({
    required this.downMultiplier,
    required this.upMultiplier,
    required this.amplitudeMultiplier,
    required this.minDownDuration,
    required this.repDebounce,
  });

  /// Face metric must exceed `baseline * downMultiplier` to enter the down
  /// phase.
  final double downMultiplier;

  /// Face metric must drop below `baseline * upMultiplier` to leave the down
  /// phase (hysteresis; always smaller than [downMultiplier]).
  final double upMultiplier;

  /// Peak face metric during the down phase must exceed
  /// `baseline * amplitudeMultiplier` for the rep to count.
  final double amplitudeMultiplier;

  /// Minimum time the face must stay in the down position.
  final Duration minDownDuration;

  /// Minimum time between two counted repetitions.
  final Duration repDebounce;

  static _RepSensitivityConfig of(RepSensitivity sensitivity) {
    switch (sensitivity) {
      case RepSensitivity.easy:
        return const _RepSensitivityConfig(
          downMultiplier: 1.05,
          upMultiplier: 1.02,
          amplitudeMultiplier: 1.03,
          minDownDuration: Duration(milliseconds: 100),
          repDebounce: Duration(milliseconds: 300),
        );
      case RepSensitivity.normal:
        return const _RepSensitivityConfig(
          downMultiplier: 1.10,
          upMultiplier: 1.04,
          amplitudeMultiplier: 1.05,
          minDownDuration: Duration(milliseconds: 150),
          repDebounce: Duration(milliseconds: 400),
        );
      case RepSensitivity.strict:
        return const _RepSensitivityConfig(
          downMultiplier: 1.16,
          upMultiplier: 1.06,
          amplitudeMultiplier: 1.08,
          minDownDuration: Duration(milliseconds: 200),
          repDebounce: Duration(milliseconds: 500),
        );
    }
  }
}

/// The current phase of a push-up repetition.
enum RepPhase {
  /// Face is at (or returning to) the top/plank position.
  up,

  /// Face has moved closer to the camera (down phase of a push-up).
  down,
}

/// Whether detection is currently active.
enum DetectorStatus {
  /// Collecting the baseline face distance while the user holds the top
  /// position (calibration).
  calibrating,

  /// Actively counting repetitions.
  counting,

  /// No face visible in the frame; counting is paused.
  noFace,

  /// The session was manually paused by the user.
  paused,
}

/// Snapshot returned by [RepDetector.detect] on every processed frame.
class RepDetectorResult {
  const RepDetectorResult({
    required this.repCount,
    required this.phase,
    required this.status,
    this.baseline,
    this.progressTowardDown = 0.0,
    this.repJustCounted = false,
    this.faceMetric,
  });

  /// Number of completed repetitions so far.
  final int repCount;

  /// Current push-up phase (only meaningful while [status] is [counting]).
  final RepPhase phase;

  /// Whether detection is calibrating, counting, or paused (no face).
  final DetectorStatus status;

  /// Calibrated baseline face metric (null until calibration completes).
  final double? baseline;

  /// Normalized 0..1 progress into the down phase (for UI feedback).
  final double progressTowardDown;

  /// True on the exact frame a repetition was counted.
  final bool repJustCounted;

  /// Raw face metric for the processed frame (null when no face).
  final double? faceMetric;

  /// Copy with a few fields replaced (used for the voice rep pulse).
  RepDetectorResult copyWith({
    int? repCount,
    RepPhase? phase,
    DetectorStatus? status,
    double? baseline,
    double? progressTowardDown,
    bool? repJustCounted,
    double? faceMetric,
  }) {
    return RepDetectorResult(
      repCount: repCount ?? this.repCount,
      phase: phase ?? this.phase,
      status: status ?? this.status,
      baseline: baseline ?? this.baseline,
      progressTowardDown: progressTowardDown ?? this.progressTowardDown,
      repJustCounted: repJustCounted ?? this.repJustCounted,
      faceMetric: faceMetric ?? this.faceMetric,
    );
  }
}

/// Pure, deterministic push-up repetition detector.
///
/// Feed one [faceMetric] per processed camera frame. The metric should be a
/// proxy for face distance — larger values mean the face is closer to the
/// camera (bounding-box area or height works well). Call [calibrate] to set
/// the baseline, or let the detector auto-calibrate from the first stable
/// readings.
///
/// All timing is injected via [now] so the class is fully unit-testable
/// without a real clock or camera.
class RepDetector {
  RepDetector({
    this.sensitivity = RepSensitivity.normal,
    this.calibrationDuration = const Duration(seconds: 1),
  });

  final RepSensitivity sensitivity;
  final Duration calibrationDuration;

  RepPhase _phase = RepPhase.up;
  DetectorStatus _status = DetectorStatus.calibrating;
  int _repCount = 0;
  double? _baseline;
  DateTime? _downSince;
  double? _peakMetric;
  DateTime? _lastRepAt;
  bool _paused = false;

  // Calibration samples (metric, timestamp).
  final List<(double, DateTime)> _calibrationSamples = [];
  DateTime? _calibrationStartedAt;

  int get repCount => _repCount;
  RepPhase get phase => _phase;
  DetectorStatus get status => _status;
  double? get baseline => _baseline;
  bool get isCalibrated => _baseline != null;

  /// Manually pause/resume detection (user action).
  void setPaused(bool paused) {
    _paused = paused;
    if (paused) {
      _downSince = null;
      _peakMetric = null;
      _status = DetectorStatus.paused;
    } else if (_baseline != null) {
      _status = DetectorStatus.counting;
    }
  }

  /// Manually set the baseline (for recalibration / tests).
  void setBaseline(double baseline) {
    _baseline = baseline;
    _status = DetectorStatus.counting;
    _calibrationSamples.clear();
  }

  /// Reset the counter and phase without changing calibration.
  void resetCount() {
    _repCount = 0;
    _phase = RepPhase.up;
    _downSince = null;
    _peakMetric = null;
    _lastRepAt = null;
  }

  /// Manually adjust the rep count (e.g. user correction via +/- buttons).
  /// Clamped to [0, 10000].
  void adjustCount(int delta) {
    _repCount = (_repCount + delta).clamp(0, 10000);
  }

  /// Set the rep count directly (used by voice counting, which speaks an
  /// absolute number instead of incrementing). Clamped to [0, 10000].
  void setCount(int value) {
    _repCount = value.clamp(0, 10000);
  }

  /// Process one camera frame and return the resulting detector state.
  ///
  /// Set [isStable] to false when the phone itself is tilting or rotating.
  /// The face metric changes caused by device motion are ignored and any
  /// in-progress down phase is aborted so camera tilt cannot count a rep.
  RepDetectorResult detect({
    required double? faceMetric,
    required DateTime now,
    bool isStable = true,
  }) {
    // User-paused state wins over everything.
    if (_paused) {
      return RepDetectorResult(
        repCount: _repCount,
        phase: _phase,
        status: DetectorStatus.paused,
        baseline: _baseline,
        faceMetric: faceMetric,
      );
    }

    // No face: pause counting gracefully and discard partial calibration so
    // it cannot finish instantly with stale samples when the face returns.
    if (faceMetric == null) {
      _downSince = null;
      _peakMetric = null;
      _calibrationSamples.clear();
      _calibrationStartedAt = null;
      _status = DetectorStatus.noFace;
      return RepDetectorResult(
        repCount: _repCount,
        phase: _phase,
        status: DetectorStatus.noFace,
        baseline: _baseline,
        faceMetric: null,
      );
    }

    // Auto-calibration: collect samples while the user holds the top
    // position, then adopt the average as the baseline.
    if (_baseline == null) {
      _status = DetectorStatus.calibrating;
      final startedAt = _calibrationStartedAt ?? now;
      _calibrationStartedAt = startedAt;
      _calibrationSamples.add((faceMetric, now));
      final elapsed = now.difference(startedAt);
      if (elapsed >= calibrationDuration && _calibrationSamples.isNotEmpty) {
        _baseline =
            _calibrationSamples.map((e) => e.$1).reduce((a, b) => a + b) /
            _calibrationSamples.length;
        _phase = RepPhase.up;
        _status = DetectorStatus.counting;
        _calibrationSamples.clear();
      }
      return RepDetectorResult(
        repCount: _repCount,
        phase: _phase,
        status: _status,
        baseline: _baseline,
        progressTowardDown: 0.0,
        faceMetric: faceMetric,
      );
    }

    if (!isStable) {
      _phase = RepPhase.up;
      _downSince = null;
      _peakMetric = null;
      _status = DetectorStatus.counting;
      return RepDetectorResult(
        repCount: _repCount,
        phase: _phase,
        status: _status,
        baseline: _baseline,
        faceMetric: faceMetric,
      );
    }

    return _count(faceMetric: faceMetric, now: now);
  }

  RepDetectorResult _count({
    required double faceMetric,
    required DateTime now,
  }) {
    final config = _RepSensitivityConfig.of(sensitivity);
    final baseline = _baseline!;
    final downThreshold = baseline * config.downMultiplier;
    final upThreshold = baseline * config.upMultiplier;

    bool justCounted = false;
    double progress = 0.0;

    switch (_phase) {
      case RepPhase.up:
        progress = _progressIntoDown(faceMetric, baseline, downThreshold);
        if (faceMetric > downThreshold) {
          _phase = RepPhase.down;
          _downSince = now;
          _peakMetric = faceMetric;
          progress = 1.0;
        }
        break;

      case RepPhase.down:
        _peakMetric = (_peakMetric ?? faceMetric) > faceMetric
            ? _peakMetric
            : faceMetric;
        progress = 1.0;

        if (faceMetric < upThreshold) {
          // Candidate completion of down -> up.
          final downSince = _downSince;
          final lastRepAt = _lastRepAt;
          final downDuration = downSince == null
              ? Duration.zero
              : now.difference(downSince);
          final amplitudeOk =
              (_peakMetric ?? faceMetric) >=
              baseline * config.amplitudeMultiplier;
          final durationOk = downDuration >= config.minDownDuration;
          final debounceOk =
              lastRepAt == null ||
              now.difference(lastRepAt) >= config.repDebounce;

          if (amplitudeOk && durationOk && debounceOk) {
            _repCount++;
            _lastRepAt = now;
            justCounted = true;
          }

          _phase = RepPhase.up;
          _downSince = null;
          _peakMetric = null;
        }
        break;
    }

    _status = DetectorStatus.counting;
    return RepDetectorResult(
      repCount: _repCount,
      phase: _phase,
      status: _status,
      baseline: baseline,
      progressTowardDown: progress.clamp(0.0, 1.0),
      repJustCounted: justCounted,
      faceMetric: faceMetric,
    );
  }

  double _progressIntoDown(
    double metric,
    double baseline,
    double downThreshold,
  ) {
    final range = downThreshold - baseline;
    if (range <= 0) return 0.0;
    return ((metric - baseline) / range).clamp(0.0, 1.0);
  }
}
