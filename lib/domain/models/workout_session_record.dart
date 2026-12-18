import '../../features/health/domain/heart_rate_summary.dart';
import '../../features/health/domain/heart_rate_sync_status.dart';
import '../models/enums.dart';
import '../models/local_date.dart';

/// A newly persisted completed workout, returned from
/// `WorkoutRepository.saveCompletedSession`.
class SavedWorkoutSession {
  const SavedWorkoutSession({
    required this.id,
    required this.startedAt,
    required this.endedAt,
    required this.repCount,
  });

  final String id;
  final DateTime startedAt;
  final DateTime endedAt;
  final int repCount;
}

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
    this.startedAt,
    this.durationSeconds,
    this.heartRate,
    this.heartRateStatus,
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
  final DateTime? startedAt;
  final int? durationSeconds;
  final HeartRateSummary? heartRate;

  /// The persisted heart-rate sync state, or `null` when no health row exists
  /// (for example the integration was off when the workout was saved).
  final HeartRateSyncStatus? heartRateStatus;

  bool get countsTowardProgress {
    return status == WorkoutSessionStatus.completed && repCount > 0;
  }

  LocalDate get localDate => LocalDate.fromDateTime(completedAt);
}
