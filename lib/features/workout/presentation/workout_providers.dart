import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../data/repositories/workout_repository_provider.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/device_tilt_stabilizer.dart';
import '../domain/face_metric.dart';
import '../domain/face_metric_smoother.dart';
import '../domain/face_position_stabilizer.dart';
import '../domain/face_presence_stabilizer.dart';
import '../domain/rep_counting_mode.dart';
import '../domain/rep_detector.dart';
import '../domain/rest_timer.dart';
import '../domain/workout_rest_behavior.dart';
import '../domain/workout_timer.dart';
import '../data/camera_service.dart';
import '../data/face_detector_service.dart';
import '../data/face_detector_service_mediapipe.dart';

/// The camera abstraction used by the workout screen.
final cameraServiceProvider = Provider<CameraService>((ref) {
  return CameraServiceImpl();
});

/// The face-detection abstraction used by the workout screen.
final faceDetectorServiceProvider = Provider<FaceDetectorService>((ref) {
  return MediaPipeFaceDetectorService();
});

/// Effective sensitivity used for a new session, seeded from saved setting.
final workoutSensitivityProvider = StateProvider<RepSensitivity>((ref) {
  return ref.watch(savedSensitivityProvider);
});

/// The rest timer shown between sets during an active workout.
final restTimerProvider =
    StateNotifierProvider<RestTimerNotifier, RestTimerStateData>(
      RestTimerNotifier.new,
    );

class RestTimerNotifier extends StateNotifier<RestTimerStateData> {
  RestTimerNotifier(this._ref)
    : super(
        RestTimerStateData(
          timer: RestTimer(
            duration: Duration(seconds: _ref.read(savedRestSecondsProvider)),
          ),
        ),
      );

  final Ref _ref;
  Timer? _tickTimer;
  bool _pausedWorkoutForRest = false;

  @override
  void dispose() {
    _tickTimer?.cancel();
    super.dispose();
  }

  RestTimer _freshTimer() {
    return RestTimer(
      duration: Duration(seconds: _ref.read(savedRestSecondsProvider)),
    );
  }

  void start() {
    // Restarting always creates a fresh timer from the saved setting. The
    // default behavior does not touch detection or the workout timer.
    final timer = _freshTimer()..start(DateTime.now());
    state = RestTimerStateData(timer: timer);

    final behavior = _ref.read(savedWorkoutRestBehaviorProvider);
    if (behavior == WorkoutRestBehavior.pause) {
      // Re-applying the pause on every start makes repeated presses restart
      // the complete pause behavior, even if the workout was resumed mid-rest.
      _pausedWorkoutForRest = true;
      _ref.read(repDetectorProvider.notifier).setWorkoutPausedForRest(true);
    } else if (_pausedWorkoutForRest) {
      _pausedWorkoutForRest = false;
      _ref.read(repDetectorProvider.notifier).setWorkoutPausedForRest(false);
    }

    _scheduleTick();
  }

  void cancel() {
    _tickTimer?.cancel();
    _tickTimer = null;
    state = RestTimerStateData(timer: _freshTimer());
    _resumeWorkoutAfterRest();
  }

  /// Pause or resume the rest countdown when the global pause/resume button is
  /// used. Does nothing when the timer is not running (pause) or not paused
  /// (resume), so it never starts or stops a timer that is not active.
  void setPaused(bool paused) {
    final now = DateTime.now();
    if (paused) {
      if (!state.timer.isRunning) return;
      state.timer.pause(now);
      _tickTimer?.cancel();
      _tickTimer = null;
      state = state.copyWith(timer: state.timer);
    } else {
      if (!state.timer.isPaused) return;
      state.timer.resume(now);
      state = state.copyWith(timer: state.timer);
      _scheduleTick();
    }
  }

  void adjustSeconds(int delta) {
    final timer = state.timer..adjustSeconds(delta);
    state = state.copyWith(timer: timer);
  }

  /// Advance the timer by one second for UI updates while running.
  void tick(DateTime now) {
    if (!state.timer.isRunning) return;
    if (state.timer.isExpiredAt(now)) {
      _tickTimer?.cancel();
      _tickTimer = null;
      state = RestTimerStateData(
        timer: _freshTimer(),
        lastTick: now,
        expired: true,
      );
      _resumeWorkoutAfterRest();
      if (_ref.read(hapticsEnabledProvider)) {
        unawaited(HapticFeedback.mediumImpact());
      }
      return;
    }
    state = state.copyWith(lastTick: now);
  }

  void _resumeWorkoutAfterRest() {
    if (!_pausedWorkoutForRest) return;
    _pausedWorkoutForRest = false;
    _ref.read(repDetectorProvider.notifier).setWorkoutPausedForRest(false);
  }

  void _scheduleTick() {
    _tickTimer?.cancel();
    _tickTimer = null;
    if (!state.timer.isRunning) return;
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      tick(DateTime.now());
    });
  }
}

class RestTimerStateData {
  RestTimerStateData({
    required this.timer,
    this.lastTick,
    this.expired = false,
  });

  final RestTimer timer;
  final DateTime? lastTick;
  final bool expired;

  RestTimerStateData copyWith({
    RestTimer? timer,
    DateTime? lastTick,
    bool? expired,
  }) {
    return RestTimerStateData(
      timer: timer ?? this.timer,
      lastTick: lastTick ?? this.lastTick,
      expired: expired ?? this.expired,
    );
  }
}

/// The rep-detector state machine for the active workout session.
final repDetectorProvider =
    NotifierProvider<RepDetectorNotifier, RepDetectorState>(
      RepDetectorNotifier.new,
    );

class RepDetectorNotifier extends Notifier<RepDetectorState> {
  StreamSubscription<CameraImage>? _frameSubscription;
  CameraService? _cameraService;
  FaceDetectorService? _faceDetector;
  FacePresenceStabilizer _facePresence = FacePresenceStabilizer();
  FacePositionStabilizer _facePosition = FacePositionStabilizer();
  FaceMetricSmoother _faceMetricSmoother = FaceMetricSmoother();
  DeviceTiltStabilizer _deviceTilt = DeviceTiltStabilizer();
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSubscription;
  double? _lastFaceMetric;
  bool _pausedWorkoutForRest = false;

  @override
  RepDetectorState build() {
    ref.onDispose(() {
      _frameSubscription?.cancel();
      _frameSubscription = null;
      _accelerometerSubscription?.cancel();
      _accelerometerSubscription = null;
      _gyroscopeSubscription?.cancel();
      _gyroscopeSubscription = null;
      // Camera/face-detector release is asynchronous; fire and forget here so
      // the notifier can be torn down synchronously.
      _cameraService?.dispose();
      _faceDetector?.dispose();
      _cameraService = null;
      _faceDetector = null;
    });

    final sensitivity = ref.read(workoutSensitivityProvider);
    final countingMode = ref.read(savedRepCountingModeProvider);
    return RepDetectorState(
      detector: RepDetector(sensitivity: sensitivity),
      result: RepDetectorResult(
        repCount: 0,
        phase: RepPhase.up,
        status: DetectorStatus.calibrating,
      ),
      status: DetectorStatus.calibrating,
      countingMode: countingMode,
    );
  }

  /// Start the camera and detection pipeline for a new session.
  Future<void> startSession() async {
    await _stopDetection();
    if (!ref.mounted) return;

    final countingMode = ref.read(savedRepCountingModeProvider);
    final detector = RepDetector(
      sensitivity: ref.read(workoutSensitivityProvider),
    );

    if (countingMode == RepCountingMode.manual) {
      _facePresence = FacePresenceStabilizer();
      _facePosition = FacePositionStabilizer();
      _faceMetricSmoother = FaceMetricSmoother();
      _deviceTilt = DeviceTiltStabilizer();
      _lastFaceMetric = null;
      _pausedWorkoutForRest = false;
      final startedAt = DateTime.now();
      state = RepDetectorState(
        detector: detector,
        result: RepDetectorResult(
          repCount: 0,
          phase: RepPhase.up,
          status: DetectorStatus.counting,
        ),
        status: DetectorStatus.counting,
        countingMode: RepCountingMode.manual,
        isSessionActive: true,
        sessionStartedAt: startedAt,
        workoutTimer: WorkoutTimer()..start(startedAt),
      );
      return;
    }

    final cameraService = ref.read(cameraServiceProvider);
    final faceDetector = ref.read(faceDetectorServiceProvider);

    try {
      await cameraService.initialize();
      await faceDetector.initialize();
      final description = cameraService.controller?.description;
      if (description != null) {
        faceDetector.configureForCamera(description);
      }
    } catch (error) {
      state = state.copyWith(error: error.toString(), isSessionActive: false);
      return;
    }

    _cameraService = cameraService;
    _faceDetector = faceDetector;

    _facePresence = FacePresenceStabilizer();
    _facePosition = FacePositionStabilizer();
    _faceMetricSmoother = FaceMetricSmoother();
    _deviceTilt = DeviceTiltStabilizer();
    _startMotionSensors();
    _lastFaceMetric = null;
    _pausedWorkoutForRest = false;
    final startedAt = DateTime.now();

    state = RepDetectorState(
      detector: detector,
      result: RepDetectorResult(
        repCount: 0,
        phase: RepPhase.up,
        status: DetectorStatus.calibrating,
      ),
      status: DetectorStatus.calibrating,
      countingMode: RepCountingMode.auto,
      isSessionActive: true,
      sessionStartedAt: startedAt,
      workoutTimer: WorkoutTimer()..start(startedAt),
    );

    var processingFrame = false;
    _frameSubscription = cameraService.frameStream.listen(
      (CameraImage image) async {
        if (processingFrame || !state.isSessionActive || state.isPaused) return;
        processingFrame = true;
        try {
          final faces = await faceDetector.detect(image);
          final now = DateTime.now();
          final face = faces.isNotEmpty ? faces.first : null;

          double? rawMetric;
          Offset? rawCenter;
          var facePositionUnreliable = false;
          if (face != null) {
            final area = reliableFaceAreaMetric(
              face.boundingBox,
              frameWidth: image.width,
              frameHeight: image.height,
            );
            final center = normalizedFaceCenter(
              face.boundingBox,
              frameWidth: image.width,
              frameHeight: image.height,
            );
            if (area == null || center == null) {
              facePositionUnreliable = true;
            } else if (state.baseline == null) {
              rawMetric = _faceMetricSmoother.add(area);
              rawCenter = center;
            } else if (_facePosition.isAligned(center)) {
              rawMetric = _faceMetricSmoother.add(area);
              rawCenter = center;
            } else {
              // Face drifted toward the edge of the frame: ignore it and
              // abort any in-progress down phase instead of counting a
              // clipped/distorted box cycle.
              facePositionUnreliable = true;
            }
          }

          if (rawMetric != null &&
              rawCenter != null &&
              state.baseline == null) {
            _facePosition.addCalibrationSample(rawCenter);
          }

          // Debounce presence so brief detector dropouts do not flip the
          // stage UI or interrupt a rep that is already in progress.
          final faceVisible = _facePresence.update(
            hasFace: rawMetric != null,
            now: now,
          );

          double? detectorMetric;
          if (faceVisible) {
            if (rawMetric != null) _lastFaceMetric = rawMetric;
            // While within the exit grace window keep feeding the last known
            // metric so the rep detector does not reset its down phase.
            detectorMetric = rawMetric ?? _lastFaceMetric;
          } else {
            _lastFaceMetric = null;
            _faceMetricSmoother.reset();
          }

          final deviceStable = _deviceTilt.isStable(now);
          final result = state.detector.detect(
            faceMetric: detectorMetric,
            now: now,
            isStable: deviceStable && !facePositionUnreliable,
          );
          if (result.baseline != null) {
            _facePosition.lock();
          }
          if (result.status == DetectorStatus.calibrating && deviceStable) {
            _deviceTilt.captureBaseline();
          }

          state = state.copyWith(
            result: result,
            status: result.status,
            repCount: result.repCount,
            phase: result.phase,
            baseline: result.baseline,
            lastUpdate: now,
            faceVisible: faceVisible,
            error: null,
          );
        } catch (error) {
          // Keep the session alive but surface the detection error; otherwise
          // a bad frame format/rotation would silently stall calibration.
          state = state.copyWith(error: error.toString());
        } finally {
          processingFrame = false;
        }
      },
      onError: (Object error, StackTrace stack) {
        state = state.copyWith(error: error.toString());
      },
    );
  }

  /// Stop detection and release the camera.
  Future<void> stopSession() async {
    await _stopDetection();
    if (!ref.mounted) return;
    state = state.copyWith(
      isSessionActive: false,
      status: DetectorStatus.paused,
      faceVisible: false,
    );
  }

  /// Finish the session and persist it if there is anything to save.
  /// Returns true if a session was saved.
  Future<bool> finishAndSave() async {
    final startedAt = state.sessionStartedAt;
    final reps = state.repCount;
    final wasActive = state.isSessionActive;
    await stopSession();
    if (!wasActive || startedAt == null || reps <= 0) {
      return false;
    }
    final repo = ref.read(workoutRepositoryProvider);
    await repo.saveCompletedSession(
      startedAt: startedAt,
      endedAt: DateTime.now(),
      repCount: reps,
    );
    return true;
  }

  void _startMotionSensors() {
    try {
      _accelerometerSubscription =
          accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval)
              .listen(
                (event) => _deviceTilt.addAccelerometer(
                  x: event.x,
                  y: event.y,
                  z: event.z,
                ),
                onError: (Object _) {},
              );
      _gyroscopeSubscription =
          gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval)
              .listen(
                (event) => _deviceTilt.addGyroscope(
                  x: event.x,
                  y: event.y,
                  z: event.z,
                  now: DateTime.now(),
                ),
                onError: (Object _) {},
              );
    } catch (_) {
      // Motion sensors unavailable (e.g. tests/simulator): continue without
      // tilt filtering.
    }
  }

  Future<void> _stopDetection() async {
    await _frameSubscription?.cancel();
    _frameSubscription = null;
    await _accelerometerSubscription?.cancel();
    _accelerometerSubscription = null;
    await _gyroscopeSubscription?.cancel();
    _gyroscopeSubscription = null;
    await _cameraService?.dispose();
    await _faceDetector?.dispose();
    _cameraService = null;
    _faceDetector = null;
    _facePresence.reset();
    _facePosition.reset();
    _faceMetricSmoother.reset();
    _deviceTilt.reset();
    _lastFaceMetric = null;
  }

  /// Manually adjust the displayed rep count (correction UI).
  void adjustReps(int delta) {
    state.detector.adjustCount(delta);
    state = state.copyWith(repCount: state.detector.repCount);
  }

  /// Pause or resume the workout timer because the rest timer started or
  /// ended (only used when the workout/rest behavior is set to pause).
  void setWorkoutPausedForRest(bool paused) {
    if (_pausedWorkoutForRest == paused) return;
    _pausedWorkoutForRest = paused;
    _syncWorkoutTimer(DateTime.now());
    state = state.copyWith(workoutTimer: state.workoutTimer);
  }

  void _syncWorkoutTimer(DateTime now) {
    if (!state.isSessionActive) return;
    final timer = state.workoutTimer;
    final shouldRun = !state.isPaused && !_pausedWorkoutForRest;
    if (shouldRun) {
      timer.resume(now);
    } else {
      timer.pause(now);
    }
  }

  /// Pause or resume the session button, affecting detection plus both the
  /// workout and rest timers. Each timer only reacts when it can: pause only
  /// affects a running timer and resume only affects a paused timer, so a
  /// timer that is not active is left untouched.
  void setPaused(bool paused) {
    if (!paused) {
      // An explicit resume releases a rest-induced workout pause so both
      // timers resume together.
      _pausedWorkoutForRest = false;
    }
    _applyPaused(paused);
  }

  /// Pause or resume the session when the app moves to the background or
  /// returns without overriding the rest-time pause behavior.
  void setLifecyclePaused(bool paused) {
    if (!state.isSessionActive) return;
    if (paused) {
      if (state.isPaused) return;
    } else if (!state.isPaused) {
      return;
    }
    _applyPaused(paused);
  }

  void _applyPaused(bool paused) {
    final now = DateTime.now();

    if (state.countingMode == RepCountingMode.manual) {
      state = state.copyWith(
        status: paused ? DetectorStatus.paused : DetectorStatus.counting,
        isPaused: paused,
      );
    } else {
      state.detector.setPaused(paused);
      state = state.copyWith(
        status: paused ? DetectorStatus.paused : DetectorStatus.counting,
        isPaused: paused,
      );
    }

    _syncWorkoutTimer(now);
    state = state.copyWith(workoutTimer: state.workoutTimer);
    ref.read(restTimerProvider.notifier).setPaused(paused);
  }

  /// Recalibrate the baseline face distance.
  void recalibrate() {
    if (state.countingMode == RepCountingMode.manual) return;
    _facePosition.reset();
    _faceMetricSmoother.reset();
    _deviceTilt.resetBaseline();
    state = state.copyWith(
      detector: RepDetector(sensitivity: state.detector.sensitivity),
      status: DetectorStatus.calibrating,
      baseline: null,
      repCount: 0,
      phase: RepPhase.up,
    );
  }
}

/// Immutable snapshot of the rep-detector UI state.
class RepDetectorState {
  RepDetectorState({
    required this.detector,
    required this.result,
    this.status = DetectorStatus.calibrating,
    this.repCount = 0,
    this.phase = RepPhase.up,
    this.baseline,
    this.isSessionActive = false,
    this.isPaused = false,
    this.sessionStartedAt,
    this.lastUpdate,
    this.error,
    this.faceVisible = false,
    this.countingMode = RepCountingMode.auto,
    WorkoutTimer? workoutTimer,
  }) : workoutTimer = workoutTimer ?? WorkoutTimer();

  final RepDetector detector;
  final DetectorStatus status;
  final int repCount;
  final RepPhase phase;
  final double? baseline;
  final bool isSessionActive;
  final bool isPaused;
  final DateTime? sessionStartedAt;
  final DateTime? lastUpdate;
  final String? error;

  /// Stabilized face presence, used to switch between the camera preview and
  /// the workout graphic overlay without flicker.
  final bool faceVisible;

  /// Whether this session counts reps via camera detection or manually.
  final RepCountingMode countingMode;

  /// Last processed detection result (kept for the overlay progress).
  final RepDetectorResult result;

  /// Elapsed workout timer, pausable while resting or globally paused.
  final WorkoutTimer workoutTimer;

  RepDetectorState copyWith({
    RepDetector? detector,
    DetectorStatus? status,
    int? repCount,
    RepPhase? phase,
    double? baseline,
    bool? isSessionActive,
    bool? isPaused,
    DateTime? sessionStartedAt,
    DateTime? lastUpdate,
    String? error,
    RepDetectorResult? result,
    bool? faceVisible,
    RepCountingMode? countingMode,
    WorkoutTimer? workoutTimer,
  }) {
    return RepDetectorState(
      detector: detector ?? this.detector,
      status: status ?? this.status,
      repCount: repCount ?? this.repCount,
      phase: phase ?? this.phase,
      baseline: baseline ?? this.baseline,
      isSessionActive: isSessionActive ?? this.isSessionActive,
      isPaused: isPaused ?? this.isPaused,
      sessionStartedAt: sessionStartedAt ?? this.sessionStartedAt,
      lastUpdate: lastUpdate ?? this.lastUpdate,
      error: error ?? this.error,
      result: result ?? this.result,
      faceVisible: faceVisible ?? this.faceVisible,
      countingMode: countingMode ?? this.countingMode,
      workoutTimer: workoutTimer ?? this.workoutTimer,
    );
  }
}
