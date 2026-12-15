import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/workout_timer.dart';

void main() {
  group('WorkoutTimer', () {
    final t0 = DateTime(2026, 12, 14, 8, 0, 0);

    test('starts from zero and counts up', () {
      final timer = WorkoutTimer();
      expect(timer.isStarted, isFalse);
      expect(timer.elapsedAt(t0), Duration.zero);

      timer.start(t0);
      expect(timer.isRunning, isTrue);
      expect(
        timer.elapsedAt(t0.add(const Duration(seconds: 5))),
        const Duration(seconds: 5),
      );
    });

    test('pause freezes elapsed time and resume continues from it', () {
      final timer = WorkoutTimer()..start(t0);
      final pausedAt = t0.add(const Duration(seconds: 10));
      timer.pause(pausedAt);

      expect(timer.isRunning, isFalse);
      expect(timer.isPaused, isTrue);
      expect(
        timer.elapsedAt(pausedAt.add(const Duration(minutes: 1))),
        const Duration(seconds: 10),
      );

      final resumedAt = pausedAt.add(const Duration(minutes: 1));
      timer.resume(resumedAt);
      expect(timer.isRunning, isTrue);
      expect(
        timer.elapsedAt(resumedAt.add(const Duration(seconds: 5))),
        const Duration(seconds: 15),
      );
    });

    test('pause and resume are idempotent', () {
      final timer = WorkoutTimer()..start(t0);
      timer.pause(t0.add(const Duration(seconds: 4)));
      timer.pause(t0.add(const Duration(seconds: 10)));
      expect(
        timer.elapsedAt(t0.add(const Duration(seconds: 20))),
        const Duration(seconds: 4),
      );

      timer.resume(t0.add(const Duration(seconds: 20)));
      timer.resume(t0.add(const Duration(seconds: 30)));
      expect(
        timer.elapsedAt(t0.add(const Duration(seconds: 25))),
        const Duration(seconds: 9),
      );
    });

    test('restart resets elapsed time', () {
      final timer = WorkoutTimer()..start(t0);
      timer.pause(t0.add(const Duration(seconds: 10)));
      timer.start(t0.add(const Duration(seconds: 20)));
      expect(
        timer.elapsedAt(t0.add(const Duration(seconds: 23))),
        const Duration(seconds: 3),
      );
    });
  });
}
