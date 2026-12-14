import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/domain/services/goal_progress_calculator.dart';

void main() {
  const calculator = GoalProgressCalculator();

  group('GoalProgressCalculator', () {
    test('daily progress uses the local completion date', () {
      final sessions = [
        _session(DateTime(2026, 12, 14, 0, 0), 12),
        _session(DateTime(2026, 12, 14, 23, 59), 8),
        _session(DateTime(2026, 12, 15, 0, 0), 99),
      ];

      final progress = calculator.daily(
        day: const LocalDate(2026, 12, 14),
        target: 50,
        sessions: sessions,
      );

      expect(progress.achieved, 20);
      expect(progress.remaining, 30);
      expect(progress.fraction, 0.4);
      expect(progress.isMet, isFalse);
    });

    test('weekly progress uses ISO weeks, Monday through Sunday', () {
      final sessions = [
        _session(DateTime(2026, 12, 13, 23, 59), 100), // previous Sunday
        _session(DateTime(2026, 12, 14, 0, 0), 10), // Monday
        _session(DateTime(2026, 12, 20, 23, 59), 15), // Sunday
        _session(DateTime(2026, 12, 21, 0, 0), 100), // next Monday
      ];

      final progress = calculator.weekly(
        day: const LocalDate(2026, 12, 20),
        target: 30,
        sessions: sessions,
      );

      expect(progress.achieved, 25);
      expect(progress.isMet, isFalse);
      expect(progress.range.start, const LocalDate(2026, 12, 14));
      expect(progress.range.end, const LocalDate(2026, 12, 20));
    });

    test('monthly progress excludes sessions from adjacent months', () {
      final sessions = [
        _session(DateTime(2026, 1, 1, 0, 0), 5),
        _session(DateTime(2026, 1, 31, 23, 59), 7),
        _session(DateTime(2026, 2, 1, 0, 0), 100),
      ];

      final progress = calculator.monthly(
        day: const LocalDate(2026, 1, 15),
        target: 20,
        sessions: sessions,
      );

      expect(progress.achieved, 12);
      expect(progress.range.start, const LocalDate(2026, 1, 1));
      expect(progress.range.end, const LocalDate(2026, 1, 31));
    });

    test('discarded and zero-rep sessions never contribute', () {
      final sessions = [
        _session(DateTime(2026, 12, 14, 8), 20),
        _session(
          DateTime(2026, 12, 14, 9),
          100,
          status: WorkoutSessionStatus.discarded,
        ),
        _session(DateTime(2026, 12, 14, 10), 0),
      ];

      final progress = calculator.daily(
        day: const LocalDate(2026, 12, 14),
        target: 20,
        sessions: sessions,
      );

      expect(progress.achieved, 20);
      expect(progress.isMet, isTrue);
      expect(progress.fraction, 1);
      expect(progress.remaining, 0);
    });

    test('snapshot combines daily, weekly and monthly totals', () {
      final sessions = [
        _session(DateTime(2026, 12, 1, 8), 20),
        _session(DateTime(2026, 12, 14, 8), 30),
        _session(DateTime(2026, 12, 19, 8), 10),
      ];
      final goals = GoalTargets(daily: 50, weekly: 300, monthly: 1200);

      final snapshot = calculator.snapshot(
        date: const LocalDate(2026, 12, 20),
        goals: goals,
        sessions: sessions,
      );

      expect(snapshot.daily.achieved, 0);
      expect(snapshot.weekly.achieved, 40);
      expect(snapshot.monthly.achieved, 60);
      expect(snapshot.goals, goals);
    });

    test('rejects non-positive targets', () {
      expect(
        () => calculator.daily(
          day: const LocalDate(2026, 12, 14),
          target: 0,
          sessions: const [],
        ),
        throwsArgumentError,
      );
    });
  });
}

WorkoutSessionRecord _session(
  DateTime completedAt,
  int reps, {
  WorkoutSessionStatus status = WorkoutSessionStatus.completed,
}) {
  return WorkoutSessionRecord(
    id: completedAt.toIso8601String(),
    completedAt: completedAt,
    repCount: reps,
    status: status,
  );
}
