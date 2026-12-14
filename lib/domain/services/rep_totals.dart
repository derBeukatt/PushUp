import '../models/local_date.dart';
import '../models/workout_session_record.dart';

/// Groups counted workout reps by the local completion date.
///
/// Discarded sessions, manual zero-rep sessions and negative values never
/// contribute to goal progress or streaks.
Map<LocalDate, int> aggregateRepsByLocalDay(
  Iterable<WorkoutSessionRecord> sessions,
) {
  final totals = <LocalDate, int>{};
  for (final session in sessions) {
    if (!session.countsTowardProgress) continue;
    totals.update(
      session.localDate,
      (value) => value + session.repCount,
      ifAbsent: () => session.repCount,
    );
  }
  return totals;
}
