import 'heart_rate_sync_status.dart';

/// Retry and scheduling rules for heart-rate sync.
///
/// Pure and clock-free: callers pass `now` when persisting `nextAttemptAt`.
class HeartRateSyncPolicy {
  const HeartRateSyncPolicy({
    this.transientBackoff = defaultTransientBackoff,
    this.noDataBackoff = defaultNoDataBackoff,
    this.resumeDebounce = const Duration(minutes: 3),
    this.defaultBatchSize = 10,
    this.defaultBackfillDays = 30,
  });

  /// Attempt 1 → +1m, 2 → +5m, 3 → +15m, 4 → +1h, 5 → +6h, 6+ → +24h.
  static const List<Duration> defaultTransientBackoff = [
    Duration(minutes: 1),
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(hours: 1),
    Duration(hours: 6),
    Duration(hours: 24),
  ];

  /// No-data is retried at most three times: +1h, +6h, +24h.
  static const List<Duration> defaultNoDataBackoff = [
    Duration(hours: 1),
    Duration(hours: 6),
    Duration(hours: 24),
  ];

  final List<Duration> transientBackoff;
  final List<Duration> noDataBackoff;
  final Duration resumeDebounce;
  final int defaultBatchSize;
  final int defaultBackfillDays;

  /// Delay before retrying a transient failure after [attempt] (1-based).
  ///
  /// The last entry is used as a cap for larger attempt counts.
  Duration transientRetryDelay(int attempt) {
    if (attempt <= 1) return transientBackoff.first;
    final index = attempt - 1;
    return transientBackoff[index.clamp(0, transientBackoff.length - 1)];
  }

  /// Delay before retrying a no-data result after [attempt] (1-based), or
  /// `null` once the retry budget is exhausted.
  Duration? noDataRetryDelay(int attempt) {
    if (attempt < 1) return noDataBackoff.first;
    if (attempt > noDataBackoff.length) return null;
    return noDataBackoff[attempt - 1];
  }

  /// Whether the integration should perform any read work.
  bool shouldSync({required bool enabled, required bool readHeartRate}) =>
      enabled && readHeartRate;

  /// Whether a sync should run based on the user's settings.
  bool isDisabled({required bool enabled, required bool readHeartRate}) =>
      !shouldSync(enabled: enabled, readHeartRate: readHeartRate);

  /// Delays are scheduled for transient failures and limited no-data retries,
  /// never for permission/unavailable/skipped states.
  bool schedulesTimerRetry(HeartRateSyncStatus status) =>
      status == HeartRateSyncStatus.failed ||
      status == HeartRateSyncStatus.noData;

  /// Computes the next attempt timestamp for a transient failure.
  DateTime nextTransientAttempt({
    required DateTime now,
    required int attempt,
  }) => now.add(transientRetryDelay(attempt));

  /// Computes the next attempt timestamp for no-data, or `null` when the
  /// retry budget is exhausted.
  DateTime? nextNoDataAttempt({required DateTime now, required int attempt}) {
    final delay = noDataRetryDelay(attempt);
    return delay == null ? null : now.add(delay);
  }
}
