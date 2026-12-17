import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_policy.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';

void main() {
  const policy = HeartRateSyncPolicy();
  final now = DateTime.utc(2026, 12, 17, 9);

  test('transient failure backoff follows the documented sequence and cap', () {
    expect(policy.transientRetryDelay(1), const Duration(minutes: 1));
    expect(policy.transientRetryDelay(2), const Duration(minutes: 5));
    expect(policy.transientRetryDelay(3), const Duration(minutes: 15));
    expect(policy.transientRetryDelay(4), const Duration(hours: 1));
    expect(policy.transientRetryDelay(5), const Duration(hours: 6));
    expect(policy.transientRetryDelay(6), const Duration(hours: 24));
    expect(policy.transientRetryDelay(20), const Duration(hours: 24));
  });

  test('no-data retries are limited to three attempts', () {
    expect(policy.noDataRetryDelay(1), const Duration(hours: 1));
    expect(policy.noDataRetryDelay(2), const Duration(hours: 6));
    expect(policy.noDataRetryDelay(3), const Duration(hours: 24));
    expect(policy.noDataRetryDelay(4), isNull);
    expect(policy.noDataRetryDelay(10), isNull);
  });

  test('next attempt timestamps are computed from now', () {
    expect(
      policy.nextTransientAttempt(now: now, attempt: 1),
      now.add(const Duration(minutes: 1)),
    );
    expect(
      policy.nextNoDataAttempt(now: now, attempt: 2),
      now.add(const Duration(hours: 6)),
    );
    expect(policy.nextNoDataAttempt(now: now, attempt: 4), isNull);
  });

  test('permission denied and unavailable do not schedule timer retries', () {
    expect(policy.schedulesTimerRetry(HeartRateSyncStatus.failed), isTrue);
    expect(policy.schedulesTimerRetry(HeartRateSyncStatus.noData), isTrue);
    expect(
      policy.schedulesTimerRetry(HeartRateSyncStatus.permissionDenied),
      isFalse,
    );
    expect(
      policy.schedulesTimerRetry(HeartRateSyncStatus.unavailable),
      isFalse,
    );
    expect(policy.schedulesTimerRetry(HeartRateSyncStatus.skipped), isFalse);
    expect(policy.schedulesTimerRetry(HeartRateSyncStatus.complete), isFalse);
  });

  test('disabled integration skips work', () {
    expect(policy.shouldSync(enabled: false, readHeartRate: true), isFalse);
    expect(policy.shouldSync(enabled: true, readHeartRate: false), isFalse);
    expect(policy.shouldSync(enabled: false, readHeartRate: false), isFalse);
    expect(policy.shouldSync(enabled: true, readHeartRate: true), isTrue);

    expect(policy.isDisabled(enabled: false, readHeartRate: true), isTrue);
  });
}
