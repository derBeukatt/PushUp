import 'package:drift/drift.dart';

import '../../../data/db/app_database.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/workout_session_record.dart';
import '../domain/heart_rate_aggregator.dart';
import '../domain/heart_rate_sample.dart';
import '../domain/heart_rate_summary.dart';
import '../domain/heart_rate_sync_status.dart';

/// A due heart-rate sync row joined with its workout window.
class PendingHeartRateSync {
  const PendingHeartRateSync({
    required this.sessionId,
    required this.startedAt,
    required this.endedAt,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
  });

  final String sessionId;
  final DateTime startedAt;
  final DateTime endedAt;
  final HeartRateSyncStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
}

/// Full persisted state of one session's heart-rate sync.
class HeartRateSyncEntry {
  const HeartRateSyncEntry({
    required this.sessionId,
    required this.windowStart,
    required this.windowEnd,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
    this.fetchedAt,
    this.lastError,
  });

  final String sessionId;
  final DateTime windowStart;
  final DateTime windowEnd;
  final HeartRateSyncStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
  final DateTime? fetchedAt;
  final String? lastError;
}

/// Parses the comma-separated source list stored on a summary row.
Set<String> parseHeartRateSourceNames(String? raw) {
  if (raw == null || raw.trim().isEmpty) return const {};
  return raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
}

/// Rebuilds a [HeartRateSummary] from a persisted row.
///
/// Returns `null` unless the row is a completed summary with average/min/max
/// values. [samples] may be empty when only the aggregate values are needed.
HeartRateSummary? heartRateSummaryFromRow(
  SessionHeartRateRow row, {
  List<HeartRateSample> samples = const [],
}) {
  if (row.status != HeartRateSyncStatus.complete) return null;
  final average = row.averageBpm;
  final min = row.minBpm;
  final max = row.maxBpm;
  if (average == null || min == null || max == null) return null;
  final coverage = Duration(seconds: row.coverageSeconds);
  final workoutDuration = row.windowEnd.isAfter(row.windowStart)
      ? row.windowEnd.difference(row.windowStart)
      : Duration.zero;
  return HeartRateSummary(
    averageBpm: average,
    minBpm: min,
    maxBpm: max,
    sampleCount: row.sampleCount,
    coverage: coverage,
    samples: samples,
    sourceNames: parseHeartRateSourceNames(row.sourceNames),
    confidence: HeartRateAggregator.confidenceFor(
      sampleCount: row.sampleCount,
      coverage: coverage,
      workoutDuration: workoutDuration,
    ),
  );
}

/// Database access for imported heart-rate summaries and samples.
class SessionHealthRepository {
  SessionHealthRepository(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  Future<({DateTime start, DateTime end, SessionHeartRateRow? existing})?>
  _context(String sessionId) async {
    final session = await (_db.select(
      _db.workoutSessions,
    )..where((t) => t.id.equals(sessionId))).getSingleOrNull();
    if (session == null) return null;
    final existing = await (_db.select(
      _db.sessionHeartRates,
    )..where((t) => t.sessionId.equals(sessionId))).getSingleOrNull();
    return (
      start: existing?.windowStart ?? session.startedAt,
      end: existing?.windowEnd ?? session.endedAt,
      existing: existing,
    );
  }

  HeartRateSyncEntry _entryFromRow(SessionHeartRateRow row) {
    return HeartRateSyncEntry(
      sessionId: row.sessionId,
      windowStart: row.windowStart,
      windowEnd: row.windowEnd,
      status: row.status,
      attempts: row.attempts,
      nextAttemptAt: row.nextAttemptAt,
      fetchedAt: row.fetchedAt,
      lastError: row.lastError,
    );
  }

  Future<HeartRateSyncEntry?> getEntry(String sessionId) async {
    final row = await (_db.select(
      _db.sessionHeartRates,
    )..where((t) => t.sessionId.equals(sessionId))).getSingleOrNull();
    if (row == null) return null;
    return _entryFromRow(row);
  }

  /// Streams the sync state for [sessionId], or `null` when no row exists.
  Stream<HeartRateSyncEntry?> watchEntry(String sessionId) {
    final query = _db.select(_db.sessionHeartRates)
      ..where((t) => t.sessionId.equals(sessionId));
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _entryFromRow(row),
    );
  }

  /// Looks up a completed session's window by id, for one-off syncs started
  /// from the session detail sheet.
  Future<SavedWorkoutSession?> getSavedSession(String sessionId) async {
    final row = await (_db.select(
      _db.workoutSessions,
    )..where((t) => t.id.equals(sessionId))).getSingleOrNull();
    if (row == null) return null;
    return SavedWorkoutSession(
      id: row.id,
      startedAt: row.startedAt,
      endedAt: row.endedAt,
      repCount: row.repCount,
    );
  }

  /// Creates a pending row if absent. Existing complete/fetching rows are
  /// left alone; failed/noData/permission rows are reset to pending while
  /// preserving their attempt counter.
  Future<void> markPending(SavedWorkoutSession session) async {
    final existing = await (_db.select(
      _db.sessionHeartRates,
    )..where((t) => t.sessionId.equals(session.id))).getSingleOrNull();
    if (existing != null) {
      if (existing.status == HeartRateSyncStatus.complete ||
          existing.status == HeartRateSyncStatus.fetching) {
        return;
      }
      await _db
          .into(_db.sessionHeartRates)
          .insertOnConflictUpdate(
            SessionHeartRatesCompanion(
              sessionId: Value(session.id),
              windowStart: Value(session.startedAt),
              windowEnd: Value(session.endedAt),
              status: const Value(HeartRateSyncStatus.pending),
              nextAttemptAt: const Value(null),
              lastError: const Value(null),
            ),
          );
      return;
    }

    await _db
        .into(_db.sessionHeartRates)
        .insert(
          SessionHeartRatesCompanion.insert(
            sessionId: session.id,
            windowStart: session.startedAt,
            windowEnd: session.endedAt,
            status: HeartRateSyncStatus.pending,
          ),
        );
  }

  Future<void> markFetching(String sessionId) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db
        .into(_db.sessionHeartRates)
        .insertOnConflictUpdate(
          SessionHeartRatesCompanion(
            sessionId: Value(sessionId),
            windowStart: Value(context.start),
            windowEnd: Value(context.end),
            status: const Value(HeartRateSyncStatus.fetching),
            nextAttemptAt: const Value(null),
            lastError: const Value(null),
          ),
        );
  }

  /// Upserts a completed summary and replaces the stored downsampled samples.
  Future<void> saveSummary(
    String sessionId,
    HeartRateSummary summary,
    String sourceNames,
  ) async {
    final context = await _context(sessionId);
    if (context == null) return;
    final normalizedSources = sourceNames.trim().isEmpty
        ? null
        : sourceNames.trim();

    await _db.transaction(() async {
      await _db
          .into(_db.sessionHeartRates)
          .insertOnConflictUpdate(
            SessionHeartRatesCompanion(
              sessionId: Value(sessionId),
              windowStart: Value(context.start),
              windowEnd: Value(context.end),
              averageBpm: Value(summary.averageBpm),
              minBpm: Value(summary.minBpm),
              maxBpm: Value(summary.maxBpm),
              sampleCount: Value(summary.sampleCount),
              coverageSeconds: Value(summary.coverage.inSeconds),
              sourceNames: Value(normalizedSources),
              status: const Value(HeartRateSyncStatus.complete),
              attempts: Value(context.existing?.attempts ?? 0),
              nextAttemptAt: const Value(null),
              fetchedAt: Value(_now()),
              lastError: const Value(null),
            ),
          );

      await (_db.delete(
        _db.heartRateSamples,
      )..where((t) => t.sessionId.equals(sessionId))).go();

      if (summary.samples.isNotEmpty) {
        await _db.batch((batch) {
          batch.insertAll(_db.heartRateSamples, [
            for (final sample in summary.samples)
              HeartRateSamplesCompanion.insert(
                sessionId: sessionId,
                timestamp: sample.at,
                bpm: sample.bpm,
                sourceName: Value(sample.sourceName),
                deviceModel: Value(sample.deviceModel),
                externalId: Value(sample.uuid),
              ),
          ]);
        });
      }
    });
  }

  Future<void> saveNoData(
    String sessionId, {
    String? message,
    int attempts = 0,
    DateTime? nextAttemptAt,
  }) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db.transaction(() async {
      await _db
          .into(_db.sessionHeartRates)
          .insertOnConflictUpdate(
            SessionHeartRatesCompanion(
              sessionId: Value(sessionId),
              windowStart: Value(context.start),
              windowEnd: Value(context.end),
              averageBpm: const Value(null),
              minBpm: const Value(null),
              maxBpm: const Value(null),
              sampleCount: const Value(0),
              coverageSeconds: const Value(0),
              sourceNames: const Value(null),
              status: const Value(HeartRateSyncStatus.noData),
              attempts: Value(attempts),
              nextAttemptAt: Value(nextAttemptAt),
              fetchedAt: Value(_now()),
              lastError: Value(message),
            ),
          );
      await (_db.delete(
        _db.heartRateSamples,
      )..where((t) => t.sessionId.equals(sessionId))).go();
    });
  }

  Future<void> saveFailure(
    String sessionId,
    String error, {
    required DateTime nextAttemptAt,
    required int attempts,
  }) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db
        .into(_db.sessionHeartRates)
        .insertOnConflictUpdate(
          SessionHeartRatesCompanion(
            sessionId: Value(sessionId),
            windowStart: Value(context.start),
            windowEnd: Value(context.end),
            status: const Value(HeartRateSyncStatus.failed),
            attempts: Value(attempts),
            nextAttemptAt: Value(nextAttemptAt),
            fetchedAt: Value(_now()),
            lastError: Value(error),
          ),
        );
  }

  Future<void> savePermissionDenied(String sessionId) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db
        .into(_db.sessionHeartRates)
        .insertOnConflictUpdate(
          SessionHeartRatesCompanion(
            sessionId: Value(sessionId),
            windowStart: Value(context.start),
            windowEnd: Value(context.end),
            status: const Value(HeartRateSyncStatus.permissionDenied),
            nextAttemptAt: const Value(null),
            fetchedAt: Value(_now()),
            lastError: const Value('Permission denied'),
          ),
        );
  }

  Future<void> saveUnavailable(String sessionId, {String? message}) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db
        .into(_db.sessionHeartRates)
        .insertOnConflictUpdate(
          SessionHeartRatesCompanion(
            sessionId: Value(sessionId),
            windowStart: Value(context.start),
            windowEnd: Value(context.end),
            status: const Value(HeartRateSyncStatus.unavailable),
            nextAttemptAt: const Value(null),
            fetchedAt: Value(_now()),
            lastError: Value(message ?? 'Health platform unavailable'),
          ),
        );
  }

  Future<void> saveSkipped(String sessionId) async {
    final context = await _context(sessionId);
    if (context == null) return;
    await _db
        .into(_db.sessionHeartRates)
        .insertOnConflictUpdate(
          SessionHeartRatesCompanion(
            sessionId: Value(sessionId),
            windowStart: Value(context.start),
            windowEnd: Value(context.end),
            status: const Value(HeartRateSyncStatus.skipped),
            nextAttemptAt: const Value(null),
            lastError: const Value(null),
          ),
        );
  }

  /// Pending rows whose retry time has arrived (or that never had one).
  Future<List<PendingHeartRateSync>> findDue({
    required DateTime now,
    int limit = 10,
  }) async {
    final immediateAttempt =
        _db.sessionHeartRates.nextAttemptAt.isNull() |
        _db.sessionHeartRates.nextAttemptAt.isSmallerOrEqualValue(now);
    final scheduledAttempt =
        _db.sessionHeartRates.nextAttemptAt.isNotNull() &
        _db.sessionHeartRates.nextAttemptAt.isSmallerOrEqualValue(now);
    final immediateStatuses = [
      HeartRateSyncStatus.pending,
      HeartRateSyncStatus.fetching,
      HeartRateSyncStatus.failed,
    ];
    final noDataPendingRetry =
        _db.sessionHeartRates.status.equalsValue(HeartRateSyncStatus.noData) &
        scheduledAttempt;
    final due =
        (_db.sessionHeartRates.status.isInValues(immediateStatuses) &
            immediateAttempt) |
        noDataPendingRetry;
    final query =
        _db.select(_db.sessionHeartRates).join([
            innerJoin(
              _db.workoutSessions,
              _db.workoutSessions.id.equalsExp(_db.sessionHeartRates.sessionId),
            ),
          ])
          ..where(due)
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)])
          ..limit(limit);

    final rows = await query.get();
    return rows.map((result) {
      final health = result.readTable(_db.sessionHeartRates);
      final session = result.readTable(_db.workoutSessions);
      return PendingHeartRateSync(
        sessionId: health.sessionId,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        status: health.status,
        attempts: health.attempts,
        nextAttemptAt: health.nextAttemptAt,
      );
    }).toList();
  }

  /// Rows blocked by permission/unavailable state. These are never scheduled
  /// by a timer; they are retried on foreground triggers once access passes.
  Future<List<PendingHeartRateSync>> findBlocked({int limit = 10}) async {
    final statuses = [
      HeartRateSyncStatus.permissionDenied,
      HeartRateSyncStatus.unavailable,
    ];
    final query =
        _db.select(_db.sessionHeartRates).join([
            innerJoin(
              _db.workoutSessions,
              _db.workoutSessions.id.equalsExp(_db.sessionHeartRates.sessionId),
            ),
          ])
          ..where(_db.sessionHeartRates.status.isInValues(statuses))
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)])
          ..limit(limit);

    final rows = await query.get();
    return rows.map((result) {
      final health = result.readTable(_db.sessionHeartRates);
      final session = result.readTable(_db.workoutSessions);
      return PendingHeartRateSync(
        sessionId: health.sessionId,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        status: health.status,
        attempts: health.attempts,
        nextAttemptAt: health.nextAttemptAt,
      );
    }).toList();
  }

  /// Completed sessions since [since] without a complete heart-rate summary.
  ///
  /// Includes sessions with no health row at all and rows that are pending,
  /// failed, or no-data (newest first).
  Future<List<WorkoutSessionRecord>> findSessionsMissingHeartRate({
    required DateTime since,
    int limit = 50,
  }) async {
    final statuses = [
      HeartRateSyncStatus.pending,
      HeartRateSyncStatus.fetching,
      HeartRateSyncStatus.failed,
      HeartRateSyncStatus.noData,
    ];
    final missingRow = _db.sessionHeartRates.sessionId.isNull();
    final retryableRow = _db.sessionHeartRates.status.isInValues(statuses);
    final query =
        _db.select(_db.workoutSessions).join([
            leftOuterJoin(
              _db.sessionHeartRates,
              _db.sessionHeartRates.sessionId.equalsExp(_db.workoutSessions.id),
            ),
          ])
          ..where(
            _db.workoutSessions.status.equalsValue(
                  WorkoutSessionStatus.completed,
                ) &
                _db.workoutSessions.endedAt.isBiggerOrEqualValue(since) &
                (missingRow | retryableRow),
          )
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)])
          ..limit(limit);

    final rows = await query.get();
    return rows.map((result) {
      final session = result.readTable(_db.workoutSessions);
      return WorkoutSessionRecord(
        id: session.id,
        completedAt: session.endedAt,
        repCount: session.repCount,
        status: session.status,
        startedAt: session.startedAt,
        durationSeconds: session.durationSeconds,
      );
    }).toList();
  }

  /// Streams the completed summary (including downsampled samples) for a
  /// session, or `null` while missing/pending/no-data.
  Stream<HeartRateSummary?> watchSummary(String sessionId) {
    final query = _db.select(_db.sessionHeartRates)
      ..where((t) => t.sessionId.equals(sessionId));
    return query.watchSingleOrNull().asyncMap((row) async {
      if (row == null || row.status != HeartRateSyncStatus.complete) {
        return null;
      }
      final samples = await _loadSamples(sessionId);
      return heartRateSummaryFromRow(row, samples: samples);
    });
  }

  /// Loads the completed summary once (used for the post-workout outcome).
  Future<HeartRateSummary?> getSummary(String sessionId) async {
    final row = await (_db.select(
      _db.sessionHeartRates,
    )..where((t) => t.sessionId.equals(sessionId))).getSingleOrNull();
    if (row == null) return null;
    final samples = await _loadSamples(sessionId);
    return heartRateSummaryFromRow(row, samples: samples);
  }

  Future<List<HeartRateSample>> _loadSamples(String sessionId) async {
    final rows =
        await (_db.select(_db.heartRateSamples)
              ..where((t) => t.sessionId.equals(sessionId))
              ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
            .get();
    return rows
        .map(
          (r) => HeartRateSample(
            at: r.timestamp,
            bpm: r.bpm,
            sourceName: r.sourceName,
            deviceModel: r.deviceModel,
            uuid: r.externalId,
          ),
        )
        .toList();
  }

  /// Removes all imported summaries and samples (privacy action).
  Future<void> clearAllImportedData() async {
    await _db.transaction(() async {
      await _db.delete(_db.heartRateSamples).go();
      await _db.delete(_db.sessionHeartRates).go();
    });
  }
}
