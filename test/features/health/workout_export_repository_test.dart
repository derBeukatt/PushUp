import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/data/workout_export_repository.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';
import 'package:pushup_tracker/features/health/domain/workout_export_status.dart';

void main() {
  group('WorkoutExportRepository', () {
    late AppDatabase db;
    late WorkoutRepository workouts;
    late WorkoutExportRepository repo;
    late DateTime now;
    final start = DateTime(2026, 12, 17, 9);
    final end = start.add(const Duration(minutes: 4));

    setUp(() async {
      now = DateTime(2026, 12, 17, 10);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      workouts = WorkoutRepository(db);
      await workouts.ensureDefaults();
      repo = WorkoutExportRepository(db, now: () => now);
    });

    tearDown(() async {
      await db.close();
    });

    Future<SavedWorkoutSession> saveSession({
      DateTime? startedAt,
      DateTime? endedAt,
      int reps = 20,
    }) {
      return workouts.saveCompletedSession(
        startedAt: startedAt ?? start,
        endedAt: endedAt ?? end,
        repCount: reps,
      );
    }

    test('markPending creates one pending export row', () async {
      final saved = await saveSession();
      await repo.markPending(saved);

      final entry = await repo.getEntry(saved.id);
      expect(entry, isNotNull);
      expect(entry!.status, WorkoutExportStatus.pending);
      expect(entry.attempts, 0);
      expect(entry.nextAttemptAt, isNull);
      expect(entry.exportedAt, isNull);
    });

    test('markPending never resets an already written export', () async {
      final saved = await saveSession();
      await repo.markPending(saved);
      await repo.markWritten(saved.id);
      final written = await repo.getEntry(saved.id);
      expect(written!.status, WorkoutExportStatus.written);
      expect(written.exportedAt, now);
      expect(written.attempts, 1);

      await repo.markPending(saved);

      final entry = await repo.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.written);
      expect(entry.exportedAt, now);
      expect(entry.attempts, 1);
    });

    test('markFailure stores backoff and findDue respects it', () async {
      final saved = await saveSession();
      await repo.markPending(saved);
      await repo.markFailure(
        saved.id,
        'Could not save workout',
        nextAttemptAt: now.add(const Duration(minutes: 5)),
        attempts: 2,
      );

      final freed = await repo.getEntry(saved.id);
      expect(freed!.status, WorkoutExportStatus.failed);
      expect(freed.attempts, 2);
      expect(freed.nextAttemptAt, now.add(const Duration(minutes: 5)));
      expect(freed.lastError, 'Could not save workout');

      expect(
        await repo.findDue(now: now.add(const Duration(minutes: 4))),
        isEmpty,
      );
      final due = await repo.findDue(now: now.add(const Duration(minutes: 5)));
      expect(due, hasLength(1));
      expect(due.single.sessionId, saved.id);
      expect(due.single.startedAt, start);
      expect(due.single.endedAt, end);
      expect(due.single.status, WorkoutExportStatus.failed);
    });

    test('findDue returns pending export rows newest first', () async {
      final older = await saveSession(
        startedAt: start.subtract(const Duration(hours: 2)),
        endedAt: end.subtract(const Duration(hours: 2)),
      );
      final newer = await saveSession(
        startedAt: start.subtract(const Duration(hours: 1)),
        endedAt: end.subtract(const Duration(hours: 1)),
      );
      await repo.markPending(older);
      await repo.markPending(newer);

      final due = await repo.findDue(now: now);

      expect(due.map((e) => e.sessionId), [newer.id, older.id]);
    });

    test('markSkipped removes an export from due work', () async {
      final saved = await saveSession();
      await repo.markPending(saved);
      await repo.markSkipped(saved.id);

      final entry = await repo.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.skipped);
      expect(entry.nextAttemptAt, isNull);
      expect(await repo.findDue(now: now), isEmpty);
    });

    test('clearing imported heart rate keeps export bookkeeping', () async {
      final saved = await saveSession();
      final health = SessionHealthRepository(db, now: () => now);
      await health.markPending(saved);
      await health.saveSummary(
        saved.id,
        const HeartRateSummary(
          averageBpm: 130,
          minBpm: 110,
          maxBpm: 150,
          sampleCount: 3,
          coverage: Duration(seconds: 90),
          samples: [],
          sourceNames: {'Apple Watch'},
          confidence: HeartRateConfidence.low,
        ),
        'Apple Watch',
      );
      await repo.markPending(saved);
      await repo.markWritten(saved.id);

      await health.clearAllImportedData();

      expect(await health.getEntry(saved.id), isNull);
      expect(await health.getSummary(saved.id), isNull);
      final export = await repo.getEntry(saved.id);
      expect(export!.status, WorkoutExportStatus.written);
    });
  });
}
