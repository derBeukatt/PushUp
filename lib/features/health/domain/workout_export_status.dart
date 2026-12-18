/// Lifecycle of the optional Apple Health / Health Connect workout export for
/// one saved workout.
///
/// Persisted as the enum name by `SessionWorkoutExports.status` in schema v3.
enum WorkoutExportStatus { pending, written, failed, skipped }

extension WorkoutExportStatusState on WorkoutExportStatus {
  /// Whether a foreground sync should process this export row.
  bool get isDueCandidate =>
      this == WorkoutExportStatus.pending || this == WorkoutExportStatus.failed;

  bool get isWritten => this == WorkoutExportStatus.written;
}
