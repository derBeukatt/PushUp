/// Lifecycle of the heart-rate retrieval for one saved workout.
///
/// Persisted as the enum name by `SessionHeartRates.status` in schema v2.
enum HeartRateSyncStatus {
  pending,
  fetching,
  complete,
  noData,
  permissionDenied,
  unavailable,
  failed,
  skipped,
}

extension HeartRateSyncStatusState on HeartRateSyncStatus {
  /// Whether a scheduled/foreground sync should process this row.
  bool get isDueCandidate =>
      this == HeartRateSyncStatus.pending ||
      this == HeartRateSyncStatus.fetching ||
      this == HeartRateSyncStatus.failed ||
      this == HeartRateSyncStatus.noData;

  bool get hasSummary => this == HeartRateSyncStatus.complete;

  bool get needsAttention => this == HeartRateSyncStatus.failed;

  bool get isUnavailableState =>
      this == HeartRateSyncStatus.permissionDenied ||
      this == HeartRateSyncStatus.unavailable ||
      this == HeartRateSyncStatus.skipped;
}
