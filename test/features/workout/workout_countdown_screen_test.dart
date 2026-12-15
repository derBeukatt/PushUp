import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/workout/data/camera_service.dart';
import 'package:pushup_tracker/features/workout/data/face_detector_service.dart';
import 'package:pushup_tracker/features/workout/data/face_model.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_countdown_screen.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

class _FakeCameraService implements CameraService {
  int initializeCalls = 0;
  int disposeCalls = 0;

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
  Future<void> dispose() async {
    disposeCalls++;
  }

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

GoRouter _buildTestRouter() {
  return GoRouter(
    initialLocation: '/countdown',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) =>
            const Scaffold(body: Center(child: Text('Dashboard'))),
      ),
      GoRoute(
        path: '/countdown',
        builder: (context, state) => const WorkoutCountdownScreen(),
      ),
      GoRoute(
        path: '/workout',
        builder: (context, state) => const WorkoutScreen(),
      ),
    ],
  );
}

void main() {
  testWidgets('counts 3 to 1 and starts calibration one second early', (
    tester,
  ) async {
    final camera = _FakeCameraService();
    final detector = _FakeFaceDetectorService();
    final router = _buildTestRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cameraServiceProvider.overrideWithValue(camera),
          faceDetectorServiceProvider.overrideWithValue(detector),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    expect(find.byType(WorkoutCountdownScreen), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('Get into your push-up start position.'), findsOneWidget);
    expect(find.text('Push-up start position'), findsOneWidget);
    expect(camera.initializeCalls, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2'), findsOneWidget);
    expect(camera.initializeCalls, 0);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1'), findsOneWidget);
    await tester.pump();
    expect(camera.initializeCalls, 1);
    expect(detector.initializeCalls, 1);
    expect(find.byType(WorkoutCountdownScreen), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect(find.byType(WorkoutCountdownScreen), findsNothing);
    expect(camera.initializeCalls, 1);
    expect(detector.initializeCalls, 1);
  });

  testWidgets('cancel returns to dashboard and stops early session start', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        savedRepCountingModeProvider.overrideWith(
          () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
        ),
      ],
    );
    addTearDown(container.dispose);
    final router = _buildTestRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(container.read(repDetectorProvider).isSessionActive, isTrue);

    await tester.tap(find.byTooltip('Cancel countdown'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Dashboard'), findsOneWidget);
    expect(container.read(repDetectorProvider).isSessionActive, isFalse);
  });
}
