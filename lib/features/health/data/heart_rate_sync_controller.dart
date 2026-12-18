// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import '../../../domain/models/workout_session_record.dart';
import '../domain/health_availability.dart';
import '../domain/health_read_access.dart';
import '../domain/heart_rate_aggregator.dart';
import '../domain/heart_rate_sync_policy.dart';
import '../domain/heart_rate_sync_status.dart';
import 'health_service.dart';
import 'session_health_repository.dart';

/// Result of one foreground sync attempt, used to update post-workout
/// feedback without blocking navigation.
class HeartRateSyncOutcome {
  const HeartRateSyncOutcome({this.status, this.averageBpm});

  final HeartRateSyncStatus? status;
  final int? averageBpm;
}

/// Foreground orchestration of heart-rate retrieval for saved workouts.
///
/// Owns a single-flight queue so at most one platform read runs at a time,
/// persists retry state in SQLite, and schedules limited retries for transient
/// failures and no-data results.
class HeartRateSyncController {
  HeartRateSyncController({
    required SessionHealthRepository repository,
    required HealthService healthService,
    required bool Function() isEnabled,
    required bool Function() readHeartRateEnabled,
    int Function()? backfillDays,
    DateTime Function()? now,
    HeartRateSyncPolicy policy = const HeartRateSyncPolicy(),
    HeartRateAggregator aggregator = const HeartRateAggregator(),
    void Function(DateTime at)? onSynced,
  }) : _repository = repository,
       _healthService = healthService,
       _isEnabled = isEnabled,
       _readHeartRateEnabled = readHeartRateEnabled,
       _backfillDays = backfillDays ?? (() => policy.defaultBackfillDays),
       _now = now ?? DateTime.now,
       _policy = policy,
       _aggregator = aggregator,
       _onSynced = onSynced;

  final SessionHealthRepository _repository;
  final HealthService _healthService;
  final bool Function() _isEnabled;
  final bool Function() _readHeartRateEnabled;
  final int Function() _backfillDays;
  final DateTime Function() _now;
  final HeartRateSyncPolicy _policy;
  final HeartRateAggregator _aggregator;
  final void Function(DateTime at)? _onSynced;

  /// Tail of the serialized work queue. Completed futures never carry errors,
  /// so a failed action cannot poison later work.
  Future<void> _queueTail = Future.value();
  DateTime? _lastResumeTriggerAt;

  bool get _shouldSync => _policy.shouldSync(
    enabled: _isEnabled(),
    readHeartRate: _readHeartRateEnabled(),
  );

  /// Serializes [action] behind any currently running sync, guaranteeing a
  /// single platform read at a time.
  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _queueTail;
    final gate = Completer<void>();
    _queueTail = gate.future;
    return previous.then((_) async {
      try {
        return await action();
      } finally {
        if (!gate.isCompleted) gate.complete();
      }
    });
  }

  /// Persists a pending row (if needed) for a freshly completed workout and
  /// fetches its heart rate. Callers on the workout screen do not await this.
  Future<HeartRateSyncOutcome?> enqueue(SavedWorkoutSession session) async {
    if (!_shouldSync) return null;
    await _repository.markPending(session);
    return _serialized(() async {
      await _syncSession(
        session.id,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
      );
      final entry = await _repository.getEntry(session.id);
      final summary = await _repository.getSummary(session.id);
      return HeartRateSyncOutcome(
        status: entry?.status,
        averageBpm: summary?.averageBpm,
      );
    });
  }

  /// Immediately re-fetches heart rate for one session (detail-sheet
  /// "Refresh heart rate" / "Fetch heart rate for this workout" actions).
  Future<HeartRateSyncOutcome?> syncSessionNow(String sessionId) async {
    if (!_shouldSync) return null;
    return _serialized(() async {
      final session = await _repository.getSavedSession(sessionId);
      if (session == null) return null;
      await _syncSession(
        sessionId,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        force: true,
      );
      final entry = await _repository.getEntry(sessionId);
      final summary = await _repository.getSummary(sessionId);
      return HeartRateSyncOutcome(
        status: entry?.status,
        averageBpm: summary?.averageBpm,
      );
    });
  }

  /// Manual "Sync now" action: retries retryable/past sessions immediately
  /// (ignoring scheduled delays) and reports progress.
  Future<int> syncNow({
    void Function(int completed, int total)? onProgress,
    DateTime? now,
  }) {
    return backfill(force: true, onProgress: onProgress, now: now);
  }

  /// Processes rows whose retry time has arrived. Returns how many rows were
  /// attempted.
  Future<int> processDue({DateTime? now}) async {
    if (!_shouldSync) return 0;
    final at = now ?? _now();
    return _serialized(() async {
      final due = await _repository.findDue(
        now: at,
        limit: _policy.defaultBatchSize,
      );
      var processed = 0;
      for (final item in due) {
        await _syncSession(
          item.sessionId,
          startedAt: item.startedAt,
          endedAt: item.endedAt,
        );
        processed++;
      }

      // Permission-denied/unavailable rows have no timer retry. Pick them up
      // again on this foreground trigger only if the connection now passes.
      final blocked = await _repository.findBlocked(
        limit: _policy.defaultBatchSize,
      );
      if (blocked.isNotEmpty && await _connectionAllowsRead()) {
        for (final item in blocked) {
          await _syncSession(
            item.sessionId,
            startedAt: item.startedAt,
            endedAt: item.endedAt,
          );
          processed++;
        }
      }
      return processed;
    });
  }

  /// Scans completed sessions since `now - days` for missing heart-rate rows
  /// (and due failed/no-data rows), newest first, up to [limit] sessions.
  ///
  /// Set [force] for an explicit user "Sync past workouts" action to bypass
  /// existing retry delays. Returns how many sessions were attempted.
  Future<int> backfill({
    int? days,
    int? limit,
    bool force = false,
    void Function(int completed, int total)? onProgress,
    DateTime? now,
  }) async {
    if (!_shouldSync) return 0;
    final at = now ?? _now();
    final windowDays = days ?? _backfillDays();
    final batchSize = limit ?? _policy.defaultBatchSize;
    return _serialized(() async {
      final since = at.subtract(Duration(days: windowDays));
      final sessions = await _repository.findSessionsMissingHeartRate(
        since: since,
        limit: batchSize,
      );
      final blocked = force
          ? await _repository.findBlocked(limit: batchSize)
          : const <PendingHeartRateSync>[];
      final canRetryBlocked =
          blocked.isNotEmpty && await _connectionAllowsRead();
      final total = sessions.length + (canRetryBlocked ? blocked.length : 0);
      var processed = 0;
      for (final session in sessions) {
        final entry = await _repository.getEntry(session.id);
        if (!force && entry != null) {
          final next = entry.nextAttemptAt;
          if (next != null && next.isAfter(at)) continue;
          if (entry.status == HeartRateSyncStatus.noData && next == null) {
            continue;
          }
        }
        final startedAt = session.startedAt ?? session.completedAt;
        await _syncSession(
          session.id,
          startedAt: startedAt,
          endedAt: session.completedAt,
          force: force,
        );
        processed++;
        onProgress?.call(processed, total);
      }

      if (canRetryBlocked) {
        for (final item in blocked) {
          await _syncSession(
            item.sessionId,
            startedAt: item.startedAt,
            endedAt: item.endedAt,
            force: true,
          );
          processed++;
          onProgress?.call(processed, total);
        }
      }
      return processed;
    });
  }

  /// Whether the platform is currently available and read access is not
  /// explicitly denied. Used to gate foreground retries of blocked rows.
  Future<bool> _connectionAllowsRead() async {
    try {
      await _ensureConfigured();
      final availability = await _healthService.checkAvailability();
      if (availability != HealthAvailability.available) return false;
      final access = await _healthService.checkReadAccess();
      return access != HealthReadAccess.denied;
    } catch (_) {
      return false;
    }
  }

  Future<void> _ensureConfigured() async {
    try {
      await _healthService.configure();
    } catch (_) {
      // Best effort; availability checks report platform failures.
    }
  }

  /// App-resume trigger, debounced to at most once per [resumeDebounce].
  Future<void> onAppResume({DateTime? now}) async {
    if (!_shouldSync) return;
    final at = now ?? _now();
    final last = _lastResumeTriggerAt;
    if (last != null && at.difference(last) < _policy.resumeDebounce) {
      return;
    }
    _lastResumeTriggerAt = at;
    await onAppStartup(now: at);
  }

  /// Startup/foreground trigger: processes due retries and picks up sessions
  /// that never got a health row (for example after the app was killed).
  Future<void> onAppStartup({DateTime? now}) async {
    if (!_shouldSync) return;
    final at = now ?? _now();
    await processDue(now: at);
    await backfill(days: _backfillDays(), force: false, now: at);
  }

  Future<void> _syncSession(
    String sessionId, {
    required DateTime startedAt,
    required DateTime endedAt,
    bool force = false,
  }) async {
    if (!_shouldSync) {
      final existing = await _repository.getEntry(sessionId);
      if (existing != null) {
        await _repository.saveSkipped(sessionId);
      }
      return;
    }

    var entry = await _repository.getEntry(sessionId);
    if (entry == null) {
      await _repository.markPending(
        SavedWorkoutSession(
          id: sessionId,
          startedAt: startedAt,
          endedAt: endedAt,
          repCount: 0,
        ),
      );
      entry = await _repository.getEntry(sessionId);
    }
    if (entry == null) return;
    if (entry.status == HeartRateSyncStatus.complete && !force) return;

    final windowStart = entry.windowStart;
    final windowEnd = entry.windowEnd;

    await _ensureConfigured();

    HealthAvailability availability;
    try {
      availability = await _healthService.checkAvailability();
    } catch (_) {
      availability = HealthAvailability.unavailable;
    }
    if (availability != HealthAvailability.available) {
      await _repository.saveUnavailable(sessionId);
      return;
    }

    HealthReadAccess access;
    try {
      access = await _healthService.checkReadAccess();
    } catch (_) {
      access = HealthReadAccess.unknown;
    }
    if (access == HealthReadAccess.denied) {
      await _repository.savePermissionDenied(sessionId);
      return;
    }

    await _repository.markFetching(sessionId);

    HeartRateReadResult result;
    try {
      result = await _healthService.readHeartRate(
        start: windowStart,
        end: windowEnd,
      );
    } catch (_) {
      result = const HeartRateReadResult(
        status: HeartRateReadStatus.error,
        message: 'Could not read heart rate right now.',
      );
    }

    switch (result.status) {
      case HeartRateReadStatus.success:
        final summary = _aggregator.aggregate(
          samples: result.samples,
          windowStart: windowStart,
          windowEnd: windowEnd,
        );
        if (summary.sampleCount == 0) {
          await _saveNoData(
            sessionId,
            previousAttempts: entry.attempts,
            message:
                result.message ??
                'No heart rate recorded in this workout window',
          );
        } else {
          await _repository.saveSummary(
            sessionId,
            summary,
            summary.sourceNames.join(', '),
          );
          _onSynced?.call(_now());
        }
      case HeartRateReadStatus.noData:
        await _saveNoData(
          sessionId,
          previousAttempts: entry.attempts,
          message: result.message,
        );
      case HeartRateReadStatus.permissionDenied:
        await _repository.savePermissionDenied(sessionId);
      case HeartRateReadStatus.unavailable:
      case HeartRateReadStatus.deviceLocked:
      case HeartRateReadStatus.error:
        final attempts = entry.attempts + 1;
        final nextAttemptAt = _policy.nextTransientAttempt(
          now: _now(),
          attempt: attempts,
        );
        await _repository.saveFailure(
          sessionId,
          result.message ?? _defaultErrorMessage(result.status),
          nextAttemptAt: nextAttemptAt,
          attempts: attempts,
        );
    }
  }

  Future<void> _saveNoData(
    String sessionId, {
    required int previousAttempts,
    String? message,
  }) async {
    final attempts = previousAttempts + 1;
    final nextAttemptAt = _policy.nextNoDataAttempt(
      now: _now(),
      attempt: attempts,
    );
    await _repository.saveNoData(
      sessionId,
      message: message ?? 'No heart rate recorded for this workout',
      attempts: attempts,
      nextAttemptAt: nextAttemptAt,
    );
  }

  static String _defaultErrorMessage(HeartRateReadStatus status) {
    return switch (status) {
      HeartRateReadStatus.deviceLocked => 'Unlock your iPhone and try again.',
      HeartRateReadStatus.unavailable =>
        'The health platform is temporarily unavailable.',
      HeartRateReadStatus.permissionDenied =>
        'Heart-rate access is not granted.',
      HeartRateReadStatus.noData => 'No heart rate recorded for this workout',
      HeartRateReadStatus.success ||
      HeartRateReadStatus.error => 'Could not read heart rate right now.',
    };
  }
}
