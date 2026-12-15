import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/data/camera_service.dart';
import 'package:pushup_tracker/features/workout/data/face_detector_service.dart';
import 'package:pushup_tracker/features/workout/data/face_model.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_providers.dart';

class _FakeCameraService implements CameraService {
  int initializeCalls = 0;

  @override
  Future<List<CameraDescription>> get availableCameras async => const [];

  @override
  bool get isInitialized => false;

  @override
  CameraController? get controller => null;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<void> dispose() async {}

  @override
  Stream<CameraImage> get frameStream => const Stream.empty();

  @override
  Future<void> switchCamera() async {}

  @override
  void setPaused(bool paused) {}
}

class _FakeFaceDetectorService implements FaceDetectorService {
  int initializeCalls = 0;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  void configureForCamera(CameraDescription camera) {}

  @override
  Future<void> dispose() async {}

  @override
  Future<List<Face>> detect(CameraImage image) async => [];
}

void main() {
  test('manual mode starts without camera or face detection', () async {
    final camera = _FakeCameraService();
    final detector = _FakeFaceDetectorService();
    final container = ProviderContainer(
      overrides: [
        savedRepCountingModeProvider.overrideWith(
          () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
        ),
        cameraServiceProvider.overrideWithValue(camera),
        faceDetectorServiceProvider.overrideWithValue(detector),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(repDetectorProvider.notifier);
    await notifier.startSession();

    var state = container.read(repDetectorProvider);
    expect(state.countingMode, RepCountingMode.manual);
    expect(state.isSessionActive, isTrue);
    expect(state.status, DetectorStatus.counting);
    expect(camera.initializeCalls, 0);
    expect(detector.initializeCalls, 0);

    notifier.adjustReps(1);
    expect(container.read(repDetectorProvider).repCount, 1);

    notifier.setPaused(true);
    expect(container.read(repDetectorProvider).status, DetectorStatus.paused);
    notifier.setPaused(false);
    state = container.read(repDetectorProvider);
    expect(state.status, DetectorStatus.counting);
    expect(state.isPaused, isFalse);

    notifier.recalibrate();
    expect(container.read(repDetectorProvider).repCount, 1);

    await notifier.stopSession();
    expect(container.read(repDetectorProvider).isSessionActive, isFalse);
    expect(camera.initializeCalls, 0);
    expect(detector.initializeCalls, 0);
  });
}
