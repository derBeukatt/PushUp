import '../models/enums.dart';
import '../models/local_date.dart';

/// The domain view of a saved workout.
///
/// The database uses `endedAt` as the completion timestamp; that local date is
/// what goals and streaks are attributed to.
class WorkoutSessionRecord {
  WorkoutSessionRecord({
    required this.id,
    required this.completedAt,
    required this.repCount,
    this.status = WorkoutSessionStatus.completed,
  }) {
    if (repCount < 0) {
      throw ArgumentError.value(
        repCount,
        'repCount',
        'Rep count cannot be negative.',
      );
    }
  }

  final String id;
  final DateTime completedAt;
  final int repCount;
  final WorkoutSessionStatus status;

  bool get countsTowardProgress {
    return status == WorkoutSessionStatus.completed && repCount > 0;
  }

  LocalDate get localDate => LocalDate.fromDateTime(completedAt);
}
