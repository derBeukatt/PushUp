import 'dart:math' as math;

import '../models/local_date.dart';
import '../models/streak_result.dart';
import '../models/vacation_period.dart';
import '../models/workout_session_record.dart';
import 'rep_totals.dart';
import 'vacation_calendar.dart';

/// Deterministic daily-streak rules.
///
/// * A day covered by vacation/sickness mode is exempt and skipped.
/// * A non-exempt day is successful when its rep total meets the daily target.
/// * Today does not break a streak while it is still in progress; the current
///   streak ends at the most recent successful countable day.
/// * The longest streak is computed from recorded history and can be combined
///   with a previously persisted maximum.
class StreakCalculator {
  const StreakCalculator();

  StreakResult calculate({
    required LocalDate today,
    required int dailyTarget,
    required Iterable<WorkoutSessionRecord> sessions,
    Iterable<VacationPeriod> vacations = const [],
    int previousLongestStreak = 0,
  }) {
    if (dailyTarget < 1) {
      throw ArgumentError.value(
        dailyTarget,
        'dailyTarget',
        'Daily target must be positive.',
      );
    }
    if (previousLongestStreak < 0) {
      throw ArgumentError.value(
        previousLongestStreak,
        'previousLongestStreak',
        'Longest streak cannot be negative.',
      );
    }

    final totals = aggregateRepsByLocalDay(sessions);
    final calendar = VacationCalendar(vacations);

    final todayExempt = calendar.isExempt(today);
    final todayMode = calendar.modeOn(today);
    final dailyGoalMetToday =
        !todayExempt && (totals[today] ?? 0) >= dailyTarget;
    final earliest = _earliestKnownDate(today, totals.keys, calendar.periods);

    final current = _currentStreak(
      today: today,
      earliest: earliest,
      dailyTarget: dailyTarget,
      totals: totals,
      calendar: calendar,
      todayExempt: todayExempt,
      dailyGoalMetToday: dailyGoalMetToday,
    );

    final computedLongest = _longestStreak(
      earliest: earliest,
      today: today,
      dailyTarget: dailyTarget,
      totals: totals,
      calendar: calendar,
    );

    return StreakResult(
      currentStreak: current.count,
      longestStreak: math.max(previousLongestStreak, computedLongest),
      todayExempt: todayExempt,
      todayMode: todayMode,
      dailyGoalMetToday: dailyGoalMetToday,
      lastSuccessfulDate: current.lastSuccessfulDate,
    );
  }

  LocalDate _earliestKnownDate(
    LocalDate today,
    Iterable<LocalDate> workoutDays,
    Iterable<VacationPeriod> vacations,
  ) {
    var earliest = today;
    for (final day in workoutDays) {
      if (day.isBefore(earliest)) earliest = day;
    }
    for (final vacation in vacations) {
      if (vacation.startDate.isBefore(earliest)) {
        earliest = vacation.startDate;
      }
    }
    return earliest;
  }

  ({int count, LocalDate? lastSuccessfulDate}) _currentStreak({
    required LocalDate today,
    required LocalDate earliest,
    required int dailyTarget,
    required Map<LocalDate, int> totals,
    required VacationCalendar calendar,
    required bool todayExempt,
    required bool dailyGoalMetToday,
  }) {
    var cursor = today;

    // A countable day that has not met its goal yet does not break the streak;
    // evaluate as if the day were still pending until midnight.
    if (!todayExempt && !dailyGoalMetToday) {
      cursor = today.addDays(-1);
    }

    var count = 0;
    LocalDate? lastSuccessfulDate;

    while (cursor.isOnOrAfter(earliest)) {
      if (calendar.isExempt(cursor)) {
        cursor = cursor.addDays(-1);
        continue;
      }

      if ((totals[cursor] ?? 0) < dailyTarget) {
        break;
      }

      count++;
      lastSuccessfulDate ??= cursor;
      cursor = cursor.addDays(-1);
    }

    return (count: count, lastSuccessfulDate: lastSuccessfulDate);
  }

  int _longestStreak({
    required LocalDate earliest,
    required LocalDate today,
    required int dailyTarget,
    required Map<LocalDate, int> totals,
    required VacationCalendar calendar,
  }) {
    var longest = 0;
    var run = 0;

    for (var day = earliest; day.isOnOrBefore(today); day = day.addDays(1)) {
      if (calendar.isExempt(day)) continue;

      if ((totals[day] ?? 0) >= dailyTarget) {
        run++;
        if (run > longest) longest = run;
      } else {
        run = 0;
      }
    }

    return longest;
  }
}
