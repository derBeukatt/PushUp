import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/vacation_period.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/domain/services/streak_calculator.dart';

void main() {
  const calculator = StreakCalculator();
  const today = LocalDate(2026, 12, 14);

  group('StreakCalculator current streak', () {
    test('counts consecutive successful countable days including today', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([
          const LocalDate(2026, 12, 11),
          const LocalDate(2026, 12, 12),
          const LocalDate(2026, 12, 13),
          today,
        ]),
      );

      expect(result.currentStreak, 4);
      expect(result.longestStreak, 4);
      expect(result.dailyGoalMetToday, isTrue);
      expect(result.lastSuccessfulDate, today);
    });

    test(
      'today still being in progress does not break yesterday\'s streak',
      () {
        final result = calculator.calculate(
          today: today,
          dailyTarget: 20,
          sessions: _successfulDays([
            const LocalDate(2026, 12, 11),
            const LocalDate(2026, 12, 12),
            const LocalDate(2026, 12, 13),
          ]),
        );

        expect(result.currentStreak, 3);
        expect(result.longestStreak, 3);
        expect(result.dailyGoalMetToday, isFalse);
        expect(result.lastSuccessfulDate, const LocalDate(2026, 12, 13));
      },
    );

    test('a partial workout today does not break the current streak yet', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: [
          ..._successfulDays([
            const LocalDate(2026, 12, 11),
            const LocalDate(2026, 12, 12),
            const LocalDate(2026, 12, 13),
          ]),
          _session(today, reps: 10),
        ],
      );

      expect(result.currentStreak, 3);
      expect(result.dailyGoalMetToday, isFalse);
    });

    test('a missed countable day breaks the streak', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([
          const LocalDate(2026, 12, 11),
          const LocalDate(2026, 12, 12),
          today,
        ]),
      );

      expect(result.currentStreak, 1);
      expect(result.longestStreak, 2);
      expect(result.lastSuccessfulDate, today);
    });

    test('a day below target breaks the streak', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: [
          _session(const LocalDate(2026, 12, 12), reps: 19),
          _session(const LocalDate(2026, 12, 13), reps: 20),
          _session(today, reps: 20),
        ],
      );

      expect(result.currentStreak, 2);
      expect(result.longestStreak, 2);
    });

    test('vacation days are skipped without breaking the streak', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([
          const LocalDate(2026, 12, 10),
          const LocalDate(2026, 12, 11),
          today,
        ]),
        vacations: [
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 12),
            endDate: const LocalDate(2026, 12, 13),
            mode: VacationMode.vacation,
          ),
        ],
      );

      expect(result.currentStreak, 3);
      expect(result.longestStreak, 3);
      expect(result.todayExempt, isFalse);
      expect(result.lastSuccessfulDate, today);
    });

    test(
      'an active sickness period exempts today and preserves the streak',
      () {
        final result = calculator.calculate(
          today: today,
          dailyTarget: 20,
          sessions: [
            ..._successfulDays([
              const LocalDate(2026, 12, 11),
              const LocalDate(2026, 12, 12),
            ]),
            _session(today, reps: 100),
          ],
          vacations: [
            VacationPeriod(
              startDate: const LocalDate(2026, 12, 13),
              mode: VacationMode.sickness,
            ),
          ],
        );

        expect(result.currentStreak, 2);
        expect(result.longestStreak, 2);
        expect(result.todayExempt, isTrue);
        expect(result.todayMode, VacationMode.sickness);
        expect(result.dailyGoalMetToday, isFalse);
        expect(result.lastSuccessfulDate, const LocalDate(2026, 12, 12));
      },
    );

    test('reps completed on an exempt day never increment the streak', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([today]),
        vacations: [
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 14),
            mode: VacationMode.vacation,
          ),
        ],
      );

      expect(result.currentStreak, 0);
      expect(result.longestStreak, 0);
      expect(result.dailyGoalMetToday, isFalse);
      expect(result.lastSuccessfulDate, isNull);
    });

    test('all-exempt history with no workouts yields a zero streak', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: const [],
        vacations: [
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 1),
            mode: VacationMode.vacation,
          ),
        ],
      );

      expect(result.currentStreak, 0);
      expect(result.longestStreak, 0);
      expect(result.todayExempt, isTrue);
    });

    test('future sessions are ignored', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([const LocalDate(2026, 12, 15)]),
      );

      expect(result.currentStreak, 0);
      expect(result.longestStreak, 0);
      expect(result.dailyGoalMetToday, isFalse);
    });
  });

  group('StreakCalculator longest streak', () {
    test('keeps the longest run across an ordinary gap', () {
      final result = calculator.calculate(
        today: const LocalDate(2026, 12, 7),
        dailyTarget: 20,
        sessions: _successfulDays([
          const LocalDate(2026, 12, 1),
          const LocalDate(2026, 12, 2),
          const LocalDate(2026, 12, 3),
          const LocalDate(2026, 12, 5),
          const LocalDate(2026, 12, 6),
        ]),
      );

      expect(result.currentStreak, 2);
      expect(result.longestStreak, 3);
    });

    test('counts a run across a vacation gap as one streak', () {
      final result = calculator.calculate(
        today: const LocalDate(2026, 12, 8),
        dailyTarget: 20,
        sessions: _successfulDays([
          const LocalDate(2026, 12, 1),
          const LocalDate(2026, 12, 2),
          const LocalDate(2026, 12, 3),
          const LocalDate(2026, 12, 6),
          const LocalDate(2026, 12, 7),
          const LocalDate(2026, 12, 8),
        ]),
        vacations: [
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 4),
            endDate: const LocalDate(2026, 12, 5),
            mode: VacationMode.vacation,
          ),
        ],
      );

      expect(result.currentStreak, 6);
      expect(result.longestStreak, 6);
    });

    test('combines a persisted longest streak with new history', () {
      final result = calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: _successfulDays([today]),
        previousLongestStreak: 12,
      );

      expect(result.currentStreak, 1);
      expect(result.longestStreak, 12);
    });
  });

  test('rejects a non-positive daily target', () {
    expect(
      () => calculator.calculate(
        today: today,
        dailyTarget: 0,
        sessions: const [],
      ),
      throwsArgumentError,
    );
  });

  test('rejects a negative persisted longest streak', () {
    expect(
      () => calculator.calculate(
        today: today,
        dailyTarget: 20,
        sessions: const [],
        previousLongestStreak: -1,
      ),
      throwsArgumentError,
    );
  });
}

WorkoutSessionRecord _session(LocalDate day, {int reps = 20}) {
  return WorkoutSessionRecord(
    id: day.isoDate,
    completedAt: DateTime(day.year, day.month, day.day, 12),
    repCount: reps,
  );
}

Iterable<WorkoutSessionRecord> _successfulDays(List<LocalDate> days) {
  return days.map((day) => _session(day));
}
