import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/domain/workout_rest_behavior.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_providers.dart';

void main() {
  late ProviderContainer container;

  setUp(() async {
    container = ProviderContainer(
      overrides: [
        savedRepCountingModeProvider.overrideWith(
          () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
        ),
        savedRestSecondsProvider.overrideWith(
          () => SavedValueNotifier<int>(60),
        ),
        savedWorkoutRestBehaviorProvider.overrideWith(
          () => SavedValueNotifier<WorkoutRestBehavior>(
            WorkoutRestBehavior.keepRunning,
          ),
        ),
        hapticsEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(false),
        ),
      ],
    );
    await container.read(repDetectorProvider.notifier).startSession();
  });

  tearDown(() => container.dispose());

  test('fresh rest restarts from the saved setting after adjustments', () {
    final rest = container.read(restTimerProvider.notifier);

    rest.start();
    rest.adjustSeconds(-15);
    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 45),
    );

    rest.cancel();
    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 60),
    );
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);

    rest.start();
    rest.adjustSeconds(15);
    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 75),
    );
    rest.tick(DateTime.now().add(const Duration(minutes: 2)));
    expect(container.read(restTimerProvider).expired, isTrue);
    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 60),
    );
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
  });

  test('fresh rest uses the latest saved setting', () {
    final rest = container.read(restTimerProvider.notifier);
    container.read(savedRestSecondsProvider.notifier).set(90);

    rest.start();

    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 90),
    );
  });

  test('default behavior starts rest without pausing the workout', () {
    final rest = container.read(restTimerProvider.notifier);

    rest.start();
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(repDetectorProvider).status, DetectorStatus.counting);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isTrue);

    // Repeated starts restart the rest timer but trigger no side effects.
    rest.adjustSeconds(-15);
    rest.start();
    rest.start();
    expect(
      container.read(restTimerProvider).timer.duration,
      const Duration(seconds: 60),
    );
    expect(container.read(restTimerProvider).expired, isFalse);
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(restTimerProvider).timer.isRunning, isTrue);

    rest.tick(DateTime.now().add(const Duration(minutes: 2)));

    final restState = container.read(restTimerProvider);
    expect(restState.expired, isTrue);
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(repDetectorProvider).status, DetectorStatus.counting);
  });

  test('default behavior keeps detector running when rest is cancelled', () {
    final rest = container.read(restTimerProvider.notifier);

    rest.start();
    rest.cancel();

    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
  });

  test('pause/resume affects both timers and detection together', () {
    final rest = container.read(restTimerProvider.notifier);
    final detector = container.read(repDetectorProvider.notifier);
    rest.start();

    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isTrue);

    detector.setPaused(true);
    expect(container.read(repDetectorProvider).isPaused, isTrue);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isFalse);
    expect(container.read(repDetectorProvider).workoutTimer.isPaused, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
    expect(container.read(restTimerProvider).timer.isPaused, isTrue);

    // Paused timers keep their values frozen.
    final restTimer = container.read(restTimerProvider).timer;
    final frozenAt = DateTime.now().add(const Duration(seconds: 5));
    final frozen = restTimer.remainingAt(frozenAt);
    expect(
      restTimer.remainingAt(frozenAt.add(const Duration(seconds: 30))),
      frozen,
    );

    detector.setPaused(false);
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isPaused, isFalse);

    rest.cancel();
  });

  test('pause/resume leaves inactive timers unaffected', () {
    final detector = container.read(repDetectorProvider.notifier);
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);

    detector.setPaused(true);
    expect(container.read(repDetectorProvider).isPaused, isTrue);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isFalse);
    expect(container.read(repDetectorProvider).workoutTimer.isPaused, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
    expect(container.read(restTimerProvider).timer.isPaused, isFalse);

    detector.setPaused(false);
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(container.read(repDetectorProvider).workoutTimer.isRunning, isTrue);
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
    expect(container.read(restTimerProvider).timer.isPaused, isFalse);
  });

  group('pause behavior', () {
    late ProviderContainer pauseContainer;

    setUp(() async {
      pauseContainer = ProviderContainer(
        overrides: [
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
          ),
          savedRestSecondsProvider.overrideWith(
            () => SavedValueNotifier<int>(60),
          ),
          savedWorkoutRestBehaviorProvider.overrideWith(
            () => SavedValueNotifier<WorkoutRestBehavior>(
              WorkoutRestBehavior.pause,
            ),
          ),
          hapticsEnabledProvider.overrideWith(
            () => SavedValueNotifier<bool>(false),
          ),
        ],
      );
      await pauseContainer.read(repDetectorProvider.notifier).startSession();
    });

    tearDown(() => pauseContainer.dispose());

    test('rest start pauses workout time and cancel resumes it', () {
      final rest = pauseContainer.read(restTimerProvider.notifier);
      final workoutTimer = pauseContainer
          .read(repDetectorProvider)
          .workoutTimer;
      expect(workoutTimer.isRunning, isTrue);

      rest.start();
      expect(workoutTimer.isRunning, isFalse);
      final frozenAt = DateTime.now().add(const Duration(seconds: 5));
      final frozenElapsed = workoutTimer.elapsedAt(frozenAt);
      expect(
        workoutTimer.elapsedAt(frozenAt.add(const Duration(minutes: 1))),
        frozenElapsed,
      );

      rest.cancel();
      expect(workoutTimer.isRunning, isTrue);
      expect(pauseContainer.read(restTimerProvider).timer.isRunning, isFalse);
    });

    test('rest expiry resumes workout time', () {
      final rest = pauseContainer.read(restTimerProvider.notifier);
      final workoutTimer = pauseContainer
          .read(repDetectorProvider)
          .workoutTimer;

      rest.start();
      expect(workoutTimer.isRunning, isFalse);

      rest.tick(DateTime.now().add(const Duration(minutes: 2)));

      expect(pauseContainer.read(restTimerProvider).expired, isTrue);
      expect(workoutTimer.isRunning, isTrue);
    });

    test('repeated starts restart timer and pause behavior every time', () {
      final rest = pauseContainer.read(restTimerProvider.notifier);
      final workoutTimer = pauseContainer
          .read(repDetectorProvider)
          .workoutTimer;

      rest.start();
      rest.adjustSeconds(15);
      rest.start();
      final restState = pauseContainer.read(restTimerProvider);
      expect(restState.timer.duration, const Duration(seconds: 60));
      expect(restState.expired, isFalse);
      expect(restState.timer.isRunning, isTrue);
      expect(workoutTimer.isRunning, isFalse);

      // Resuming the workout during rest does not disable the setting:
      // starting the rest timer again re-applies the pause behavior.
      pauseContainer
          .read(repDetectorProvider.notifier)
          .setWorkoutPausedForRest(false);
      expect(workoutTimer.isRunning, isTrue);

      rest.start();
      expect(workoutTimer.isRunning, isFalse);

      // Repeated starts still let expiry resume the workout.
      rest.start();
      rest.start();
      rest.tick(DateTime.now().add(const Duration(minutes: 2)));
      expect(pauseContainer.read(restTimerProvider).expired, isTrue);
      expect(workoutTimer.isRunning, isTrue);
    });

    test(
      'button respects each timer state independently during rest pause',
      () {
        final rest = pauseContainer.read(restTimerProvider.notifier);
        final detector = pauseContainer.read(repDetectorProvider.notifier);
        final workoutTimer = pauseContainer
            .read(repDetectorProvider)
            .workoutTimer;

        rest.start();
        expect(workoutTimer.isRunning, isFalse);
        expect(pauseContainer.read(restTimerProvider).timer.isRunning, isTrue);

        // The workout timer is already paused, so pausing leaves it untouched
        // while the running rest timer and detection are paused.
        detector.setPaused(true);
        expect(workoutTimer.isRunning, isFalse);
        expect(workoutTimer.isPaused, isTrue);
        expect(
          workoutTimer.elapsedAt(
            DateTime.now().add(const Duration(minutes: 2)),
          ),
          workoutTimer.elapsedAt(DateTime.now()),
        );
        expect(pauseContainer.read(restTimerProvider).timer.isRunning, isFalse);
        expect(pauseContainer.read(restTimerProvider).timer.isPaused, isTrue);

        // Resuming resumes both paused timers even in rest-pause behavior.
        detector.setPaused(false);
        expect(workoutTimer.isRunning, isTrue);
        expect(pauseContainer.read(restTimerProvider).timer.isRunning, isTrue);
        expect(pauseContainer.read(restTimerProvider).timer.isPaused, isFalse);

        rest.cancel();
      },
    );
  });
}
