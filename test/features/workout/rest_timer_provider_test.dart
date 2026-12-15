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
    expect(container.read(restTimerProvider).timer.isRunning, isTrue);

    // Repeated starts restart the rest timer but trigger no side effects.
    rest.start();
    rest.start();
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
    expect(container.read(restTimerProvider).timer.isRunning, isFalse);
  });
}
