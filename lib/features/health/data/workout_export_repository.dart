import 'package:drift/drift.dart';

import '../../../data/db/app_database.dart';
import '../../../domain/models/workout_session_record.dart';
import '../domain/workout_export_status.dart';

/// A due workout export joined with its workout details.
class PendingWorkoutExport {
  const PendingWorkoutExport({
    required this.sessionId,
    required this.startedAt,
    required this.endedAt,
    required this.repCount,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
  });

  final String sessionId;
  final DateTime startedAt;
  final DateTime endedAt;
  final int repCount;
  final WorkoutExportStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
}

/// Persisted export state for one saved workout.
class WorkoutExportEntry {
  const WorkoutExportEntry({
    required this.sessionId,
    required this.status,
    required this.attempts,
    this.nextAttemptAt,
    this.exportedAt,
    this.lastError,
  });

  final String sessionId;
  final WorkoutExportStatus status;
  final int attempts;
  final DateTime? nextAttemptAt;
  final DateTime? exportedAt;
  final String? lastError;
}

/// Database access for optional workout export status.
class WorkoutExportRepository {
  WorkoutExportRepository(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _now;

  WorkoutExportEntry _entryFromRow(SessionWorkoutExportRow row) {
    return WorkoutExportEntry(
      sessionId: row.sessionId,
      status: row.status,
      attempts: row.attempts,
      nextAttemptAt: row.nextAttemptAt,
      exportedAt: row.exportedAt,
      lastError: row.lastError,
    );
  }

  Future<WorkoutExportEntry?> getEntry(String sessionId) async {
    final row = await (_db.select(
      _db.sessionWorkoutExports,
    )..where((t) => t.sessionId.equals(sessionId))).getSingleOrNull();
    return row == null ? null : _entryFromRow(row);
  }

  /// Creates or resets an export row to pending. An already-written row is
  /// never reset, so retries cannot create a second copy.
  Future<void> markPending(SavedWorkoutSession session) async {
    final existing = await getEntry(session.id);
    if (existing != null && existing.status.isWritten) return;
    await _db
        .into(_db.sessionWorkoutExports)
        .insertOnConflictUpdate(
          SessionWorkoutExportsCompanion(
            sessionId: Value(session.id),
            status: const Value(WorkoutExportStatus.pending),
            attempts: Value(existing?.attempts ?? 0),
            nextAttemptAt: const Value(null),
            lastError: const Value(null),
          ),
        );
  }

  Future<void> markWritten(String sessionId) async {
    final existing = await getEntry(sessionId);
    await _db
        .into(_db.sessionWorkoutExports)
        .insertOnConflictUpdate(
          SessionWorkoutExportsCompanion(
            sessionId: Value(sessionId),
            status: const Value(WorkoutExportStatus.written),
            attempts: Value((existing?.attempts ?? 0) + 1),
            nextAttemptAt: const Value(null),
            exportedAt: Value(_now()),
            lastError: const Value(null),
          ),
        );
  }

  Future<void> markFailure(
    String sessionId,
    String error, {
    required DateTime nextAttemptAt,
    required int attempts,
  }) async {
    await _db
        .into(_db.sessionWorkoutExports)
        .insertOnConflictUpdate(
          SessionWorkoutExportsCompanion(
            sessionId: Value(sessionId),
            status: const Value(WorkoutExportStatus.failed),
            attempts: Value(attempts),
            nextAttemptAt: Value(nextAttemptAt),
            lastError: Value(error),
          ),
        );
  }

  Future<void> markSkipped(String sessionId) async {
    final existing = await getEntry(sessionId);
    await _db
        .into(_db.sessionWorkoutExports)
        .insertOnConflictUpdate(
          SessionWorkoutExportsCompanion(
            sessionId: Value(sessionId),
            status: const Value(WorkoutExportStatus.skipped),
            attempts: Value(existing?.attempts ?? 0),
            nextAttemptAt: const Value(null),
            lastError: const Value(null),
          ),
        );
  }

  /// Pending or failed export rows whose retry time has arrived, newest first.
  Future<List<PendingWorkoutExport>> findDue({
    required DateTime now,
    int limit = 10,
  }) async {
    final dueCandidate = _db.sessionWorkoutExports.status.isInValues([
      WorkoutExportStatus.pending,
      WorkoutExportStatus.failed,
    ]);
    final dueTime =
        _db.sessionWorkoutExports.nextAttemptAt.isNull() |
        _db.sessionWorkoutExports.nextAttemptAt.isSmallerOrEqualValue(now);
    final query =
        _db.select(_db.sessionWorkoutExports).join([
            innerJoin(
              _db.workoutSessions,
              _db.workoutSessions.id.equalsExp(
                _db.sessionWorkoutExports.sessionId,
              ),
            ),
          ])
          ..where(dueCandidate & dueTime)
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)])
          ..limit(limit);

    final rows = await query.get();
    return rows.map((result) {
      final export = result.readTable(_db.sessionWorkoutExports);
      final session = result.readTable(_db.workoutSessions);
      return PendingWorkoutExport(
        sessionId: export.sessionId,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
        repCount: session.repCount,
        status: export.status,
        attempts: export.attempts,
        nextAttemptAt: export.nextAttemptAt,
      );
    }).toList();
  }
}
