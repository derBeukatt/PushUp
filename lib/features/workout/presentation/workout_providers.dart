import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../../data/repositories/workout_repository_provider.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/device_tilt_stabilizer.dart';
import '../domain/face_calibration_stabilizer.dart';
import '../domain/face_metric.dart';
import '../domain/face_position_stabilizer.dart';
import '../domain/face_presence_stabilizer.dart';
import '../domain/rep_counting_mode.dart';
import '../domain/rep_detector.dart';
import '../domain/rest_timer.dart';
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
  bool _pausedDetectorForRest = false;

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
    final timer = _freshTimer()..start(DateTime.now());
    state = RestTimerStateData(timer: timer);

    // Detection must not count reps while the user is resting. Preserve the
    // flag across repeated Start presses so expiry/cancel always resumes a
    // detector that the rest timer paused.
    if (!_pausedDetectorForRest) {
      final detectorState = _ref.read(repDetectorProvider);
      if (detectorState.isSessionActive && !detectorState.isPaused) {
        _pausedDetectorForRest = true;
        _ref.read(repDetectorProvider.notifier).setPaused(true);
      }
    }

    _scheduleTick();
  }

  void cancel() {
    _tickTimer?.cancel();
    _tickTimer = null;
    state = RestTimerStateData(timer: _freshTimer());
    _resumeDetectorIfNeeded();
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
      _resumeDetectorIfNeeded();
      if (_ref.read(hapticsEnabledProvider)) {
        unawaited(HapticFeedback.mediumImpact());
      }
      return;
    }
    state = state.copyWith(lastTick: now);
  }

  void _resumeDetectorIfNeeded() {
    if (_pausedDetectorForRest) {
      _ref.read(repDetectorProvider.notifier).setPaused(false);
      _pausedDetectorForRest = false;
    }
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
  FaceCalibrationStabilizer _calibration = FaceCalibrationStabilizer();
  DeviceTiltStabilizer _deviceTilt = DeviceTiltStabilizer();
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<GyroscopeEvent>? _gyroscopeSubscription;
  double? _lastFaceMetric;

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
      _calibration = FaceCalibrationStabilizer();
      _deviceTilt = DeviceTiltStabilizer();
      _lastFaceMetric = null;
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
        sessionStartedAt: DateTime.now(),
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
    _calibration = FaceCalibrationStabilizer();
    _deviceTilt = DeviceTiltStabilizer();
    _startMotionSensors();
    _lastFaceMetric = null;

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
      sessionStartedAt: DateTime.now(),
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

          double? detectedArea;
          Offset? detectedCenter;
          if (face != null) {
            detectedArea = reliableFaceAreaMetric(
              face.boundingBox,
              frameWidth: image.width,
              frameHeight: image.height,
            );
            detectedCenter = normalizedFaceCenter(
              face.boundingBox,
              frameWidth: image.width,
              frameHeight: image.height,
            );
          }

          final calibrationPending = state.baseline == null;
          if (calibrationPending) {
            _calibration.update(
              center: detectedArea == null ? null : detectedCenter,
              metric: detectedArea,
              now: now,
            );
          }

          double? rawMetric;
          var facePositionUnreliable = false;
          var hasPositionedFace = false;
          if (detectedArea != null && detectedCenter != null) {
            if (calibrationPending) {
              if (_calibration.isCentered) {
                rawMetric = detectedArea;
                hasPositionedFace = true;
                if (_calibration.isStableFrame) {
                  _facePosition.addCalibrationSample(detectedCenter);
                }
              } else {
                // Face is not centered yet; keep showing the camera and ask
                // the user to move toward the center.
                facePositionUnreliable = true;
              }
            } else if (_facePosition.isAligned(detectedCenter)) {
              rawMetric = detectedArea;
              hasPositionedFace = true;
            } else {
              // Face drifted toward the edge of the frame: ignore it and
              // abort any in-progress down phase instead of counting a
              // clipped/distorted box cycle.
              facePositionUnreliable = true;
            }
          } else if (face != null) {
            facePositionUnreliable = true;
          }

          // Debounce presence so brief detector dropouts do not flip the
          // stage UI or interrupt a rep that is already in progress.
          final faceVisible = _facePresence.update(
            hasFace: hasPositionedFace,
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
          }

          final deviceStable = _deviceTilt.isStable(now);
          final calibrationStable =
              !calibrationPending || _calibration.isStableFrame;
          final result = state.detector.detect(
            faceMetric: detectorMetric,
            now: now,
            isStable:
                deviceStable && !facePositionUnreliable && calibrationStable,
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
            calibrationGuidance: _calibration.guidance,
            calibrationProgress: _calibration.progress,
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
    _calibration.reset();
    _deviceTilt.reset();
    _lastFaceMetric = null;
  }

  /// Manually adjust the displayed rep count (correction UI).
  void adjustReps(int delta) {
    state.detector.adjustCount(delta);
    state = state.copyWith(repCount: state.detector.repCount);
  }

  /// Pause or resume detection without ending the session.
  void setPaused(bool paused) {
    if (state.countingMode == RepCountingMode.manual) {
      state = state.copyWith(
        status: paused ? DetectorStatus.paused : DetectorStatus.counting,
        isPaused: paused,
      );
      return;
    }
    state.detector.setPaused(paused);
    state = state.copyWith(
      status: paused ? DetectorStatus.paused : DetectorStatus.counting,
      isPaused: paused,
    );
  }

  /// Recalibrate the baseline face distance.
  void recalibrate() {
    if (state.countingMode == RepCountingMode.manual) return;
    _facePosition.reset();
    _calibration.reset();
    _deviceTilt.resetBaseline();
    state = RepDetectorState(
      detector: RepDetector(sensitivity: state.detector.sensitivity),
      result: RepDetectorResult(
        repCount: 0,
        phase: RepPhase.up,
        status: DetectorStatus.calibrating,
      ),
      status: DetectorStatus.calibrating,
      repCount: 0,
      phase: RepPhase.up,
      isSessionActive: state.isSessionActive,
      sessionStartedAt: state.sessionStartedAt,
      countingMode: state.countingMode,
      calibrationGuidance: FaceCalibrationGuidance.waitingForFace,
      calibrationProgress: 0,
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
    this.calibrationGuidance = FaceCalibrationGuidance.waitingForFace,
    this.calibrationProgress = 0,
  });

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

  /// Guidance for centering and steadying the face during calibration.
  final FaceCalibrationGuidance calibrationGuidance;

  /// Normalized 0..1 progress holding the face steady for calibration.
  final double calibrationProgress;

  /// Last processed detection result (kept for the overlay progress).
  final RepDetectorResult result;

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
    FaceCalibrationGuidance? calibrationGuidance,
    double? calibrationProgress,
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
      calibrationGuidance: calibrationGuidance ?? this.calibrationGuidance,
      calibrationProgress: calibrationProgress ?? this.calibrationProgress,
    );
  }
}
