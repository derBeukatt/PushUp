import '../models/date_range.dart';
import '../models/goal_progress.dart';
import '../models/goal_targets.dart';
import '../models/local_date.dart';
import '../models/workout_session_record.dart';
import 'rep_totals.dart';

/// Computes goal progress from completed workout sessions.
///
/// Weekly progress uses ISO-8601 weeks (Monday through Sunday), and monthly
/// progress uses calendar months. Sessions are attributed to the local date on
/// which they ended.
class GoalProgressCalculator {
  const GoalProgressCalculator();

  GoalProgress daily({
    required LocalDate day,
    required int target,
    required Iterable<WorkoutSessionRecord> sessions,
  }) {
    return _progressFor(
      DateRange(start: day, end: day),
      target,
      aggregateRepsByLocalDay(sessions),
    );
  }

  GoalProgress weekly({
    required LocalDate day,
    required int target,
    required Iterable<WorkoutSessionRecord> sessions,
  }) {
    return _progressFor(
      DateRange(start: day.isoWeekStart, end: day.isoWeekEnd),
      target,
      aggregateRepsByLocalDay(sessions),
    );
  }

  GoalProgress monthly({
    required LocalDate day,
    required int target,
    required Iterable<WorkoutSessionRecord> sessions,
  }) {
    return _progressFor(
      DateRange(start: day.monthStart, end: day.monthEnd),
      target,
      aggregateRepsByLocalDay(sessions),
    );
  }

  ProgressSnapshot snapshot({
    required LocalDate date,
    required GoalTargets goals,
    required Iterable<WorkoutSessionRecord> sessions,
  }) {
    if (!goals.isSet) {
      return ProgressSnapshot(date: date, goals: goals, progress: null);
    }

    final target = goals.target!;
    final progress = switch (goals.period!) {
      GoalPeriod.daily => daily(day: date, target: target, sessions: sessions),
      GoalPeriod.weekly => weekly(day: date, target: target, sessions: sessions),
      GoalPeriod.monthly => monthly(day: date, target: target, sessions: sessions),
    };

    return ProgressSnapshot(date: date, goals: goals, progress: progress);
  }

  int totalForRange({
    required DateRange range,
    required Iterable<WorkoutSessionRecord> sessions,
  }) {
    final totals = aggregateRepsByLocalDay(sessions);
    var total = 0;
    for (
      var day = range.start;
      day.isOnOrBefore(range.end);
      day = day.addDays(1)
    ) {
      total += totals[day] ?? 0;
    }
    return total;
  }

  GoalProgress _progressFor(
    DateRange range,
    int target,
    Map<LocalDate, int> totals,
  ) {
    if (target < 1) {
      throw ArgumentError.value(
        target,
        'target',
        'Goal targets must be positive.',
      );
    }

    var total = 0;
    for (
      var day = range.start;
      day.isOnOrBefore(range.end);
      day = day.addDays(1)
    ) {
      total += totals[day] ?? 0;
    }

    return GoalProgress(range: range, target: target, achieved: total);
  }
}
