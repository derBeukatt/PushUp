import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';

void main() {
  group('SessionHealthRepository', () {
    late AppDatabase db;
    late WorkoutRepository workouts;
    late SessionHealthRepository repo;
    late DateTime now;
    final start = DateTime(2026, 12, 17, 9);
    final end = start.add(const Duration(minutes: 4));

    setUp(() async {
      now = DateTime(2026, 12, 17, 10);
      db = AppDatabase.forTesting(NativeDatabase.memory());
      workouts = WorkoutRepository(db);
      await workouts.ensureDefaults();
      repo = SessionHealthRepository(db, now: () => now);
    });

    tearDown(() async {
      await db.close();
    });

    Future<SavedWorkoutSession> saveSession({
      String reps = '20',
      DateTime? startedAt,
      DateTime? endedAt,
    }) {
      return workouts.saveCompletedSession(
        startedAt: startedAt ?? start,
        endedAt: endedAt ?? end,
        repCount: int.parse(reps),
      );
    }

    HeartRateSummary summary({
      int average = 132,
      int min = 110,
      int max = 155,
      int sampleCount = 12,
      Duration coverage = const Duration(seconds: 180),
      List<HeartRateSample> samples = const [],
      Set<String> sources = const {'Apple Watch'},
    }) {
      return HeartRateSummary(
        averageBpm: average,
        minBpm: min,
        maxBpm: max,
        sampleCount: sampleCount,
        coverage: coverage,
        samples: samples,
        sourceNames: sources,
        confidence: HeartRateConfidence.high,
      );
    }

    test('markPending creates a pending row with the workout window', () async {
      final saved = await saveSession();
      await repo.markPending(saved);

      final entry = await repo.getEntry(saved.id);
      expect(entry, isNotNull);
      expect(entry!.status, HeartRateSyncStatus.pending);
      expect(entry.windowStart, start);
      expect(entry.windowEnd, end);
      expect(entry.attempts, 0);
    });

    test(
      'saveSummary upserts summary and replaces samples on repeated sync',
      () async {
        final saved = await saveSession();
        await repo.markPending(saved);
        await repo.markFetching(saved.id);
        expect(
          (await repo.getEntry(saved.id))!.status,
          HeartRateSyncStatus.fetching,
        );

        final firstSamples = [
          HeartRateSample(
            at: start.add(const Duration(seconds: 10)),
            bpm: 120,
            sourceName: 'Watch',
            deviceModel: 'Watch',
            uuid: 'a',
          ),
          HeartRateSample(
            at: start.add(const Duration(seconds: 40)),
            bpm: 140,
            sourceName: 'Watch',
            deviceModel: 'Watch',
            uuid: 'b',
          ),
        ];
        await repo.saveSummary(
          saved.id,
          summary(samples: firstSamples),
          'Apple Watch',
        );

        var result = await repo.watchSummary(saved.id).first;
        expect(result, isNotNull);
        expect(result!.averageBpm, 132);
        expect(result.minBpm, 110);
        expect(result.maxBpm, 155);
        expect(result.sampleCount, 12);
        expect(result.coverage, const Duration(seconds: 180));
        expect(result.samples, hasLength(2));
        expect(result.sourceNames, {'Apple Watch'});
        expect(result.confidence, HeartRateConfidence.high);

        final entry = await repo.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.complete);
        expect(entry.fetchedAt, now);
        expect(entry.lastError, isNull);

        // Second sync replaces the old sample series rather than appending.
        final secondSamples = [
          HeartRateSample(
            at: start.add(const Duration(seconds: 20)),
            bpm: 150,
            sourceName: 'Watch',
            uuid: 'c',
          ),
        ];
        await repo.saveSummary(
          saved.id,
          summary(
            average: 150,
            min: 150,
            max: 150,
            sampleCount: 1,
            coverage: const Duration(seconds: 30),
            samples: secondSamples,
            sources: {'Apple Watch', 'Pixel Watch 2'},
          ),
          'Apple Watch, Pixel Watch 2',
        );

        result = await repo.watchSummary(saved.id).first;
        expect(result!.averageBpm, 150);
        expect(result.samples, hasLength(1));
        expect(result.samples.single.bpm, 150);
        expect(await db.select(db.sessionHeartRates).get(), hasLength(1));
        expect(await db.select(db.heartRateSamples).get(), hasLength(1));
      },
    );

    test(
      'saveNoData stores status, attempts, and optional next attempt',
      () async {
        final saved = await saveSession();
        await repo.markPending(saved);
        final next = now.add(const Duration(hours: 1));
        await repo.saveNoData(
          saved.id,
          message: 'Nothing yet',
          attempts: 1,
          nextAttemptAt: next,
        );

        final entry = await repo.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.noData);
        expect(entry.attempts, 1);
        expect(entry.nextAttemptAt, next);
        expect(entry.lastError, 'Nothing yet');
        expect(await repo.watchSummary(saved.id).first, isNull);
      },
    );

    test('saveFailure records backoff state and error message', () async {
      final saved = await saveSession();
      await repo.markPending(saved);
      final next = now.add(const Duration(minutes: 5));
      await repo.saveFailure(
        saved.id,
        'Temporary error',
        nextAttemptAt: next,
        attempts: 2,
      );

      final entry = await repo.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.failed);
      expect(entry.attempts, 2);
      expect(entry.nextAttemptAt, next);
      expect(entry.lastError, 'Temporary error');
    });

    test('savePermissionDenied and saveUnavailable clear timers', () async {
      final denied = await saveSession();
      await repo.savePermissionDenied(denied.id);
      final deniedEntry = await repo.getEntry(denied.id);
      expect(deniedEntry!.status, HeartRateSyncStatus.permissionDenied);
      expect(deniedEntry.nextAttemptAt, isNull);

      final unavailable = await saveSession();
      await repo.saveUnavailable(unavailable.id);
      final unavailableEntry = await repo.getEntry(unavailable.id);
      expect(unavailableEntry!.status, HeartRateSyncStatus.unavailable);
      expect(unavailableEntry.nextAttemptAt, isNull);
    });

    test('findDue respects status, nextAttemptAt, and newest-first order', () async {
      final due = await saveSession(startedAt: start, endedAt: end);
      await repo.markPending(due);

      final future = await saveSession(
        startedAt: start.subtract(const Duration(hours: 2)),
        endedAt: end.subtract(const Duration(hours: 2)),
      );
      await repo.saveFailure(
        future.id,
        'Later',
        nextAttemptAt: now.add(const Duration(minutes: 1)),
        attempts: 1,
      );

      final noDataDue = await saveSession(
        startedAt: start.add(const Duration(hours: 1)),
        endedAt: end.add(const Duration(hours: 1)),
      );
      await repo.saveNoData(
        noDataDue.id,
        attempts: 1,
        nextAttemptAt: now.subtract(const Duration(seconds: 1)),
      );

      final noDataExhausted = await saveSession(
        startedAt: start.subtract(const Duration(hours: 3)),
        endedAt: end.subtract(const Duration(hours: 3)),
      );
      await repo.saveNoData(
        noDataExhausted.id,
        attempts: 4,
        nextAttemptAt: null,
      );

      final complete = await saveSession(
        startedAt: start.add(const Duration(hours: 2)),
        endedAt: end.add(const Duration(hours: 2)),
      );
      await repo.saveSummary(
        complete.id,
        summary(samples: const []),
        'Apple Watch',
      );

      final blocked = await saveSession(
        startedAt: start.add(const Duration(hours: 3)),
        endedAt: end.add(const Duration(hours: 3)),
      );
      await repo.savePermissionDenied(blocked.id);

      final dueRows = await repo.findDue(now: now);
      expect(dueRows.map((e) => e.sessionId), [noDataDue.id, due.id]);
      expect(dueRows.first.startedAt, start.add(const Duration(hours: 1)));
      expect(dueRows.last.endedAt, end);

      final laterRows = await repo.findDue(
        now: now.add(const Duration(minutes: 1)),
      );
      expect(laterRows.map((e) => e.sessionId), [
        noDataDue.id,
        due.id,
        future.id,
      ]);

      // findDue never includes permissionDenied, complete, or exhausted noData.
      expect(laterRows.any((e) => e.sessionId == noDataExhausted.id), isFalse);
      expect(laterRows.any((e) => e.sessionId == complete.id), isFalse);
      expect(laterRows.any((e) => e.sessionId == blocked.id), isFalse);
    });

    test('findSessionsMissingHeartRate includes missing/pending/failed/noData '
        'and excludes complete, newest first', () async {
      final missing = await saveSession(startedAt: start, endedAt: end);
      final pending = await saveSession(
        startedAt: start.add(const Duration(hours: 1)),
        endedAt: end.add(const Duration(hours: 1)),
      );
      await repo.markPending(pending);
      final failed = await saveSession(
        startedAt: start.add(const Duration(hours: 2)),
        endedAt: end.add(const Duration(hours: 2)),
      );
      await repo.saveFailure(
        failed.id,
        'error',
        nextAttemptAt: now,
        attempts: 1,
      );
      final noData = await saveSession(
        startedAt: start.add(const Duration(hours: 3)),
        endedAt: end.add(const Duration(hours: 3)),
      );
      await repo.saveNoData(noData.id, attempts: 1, nextAttemptAt: now);
      final complete = await saveSession(
        startedAt: start.add(const Duration(hours: 4)),
        endedAt: end.add(const Duration(hours: 4)),
      );
      await repo.saveSummary(complete.id, summary(), 'Apple Watch');
      final old = await saveSession(
        startedAt: start.subtract(const Duration(days: 40)),
        endedAt: end.subtract(const Duration(days: 40)),
      );

      final sessions = await repo.findSessionsMissingHeartRate(
        since: now.subtract(const Duration(days: 30)),
      );
      expect(sessions.map((s) => s.id), [
        noData.id,
        failed.id,
        pending.id,
        missing.id,
      ]);
      expect(sessions.any((s) => s.id == complete.id), isFalse);
      expect(sessions.any((s) => s.id == old.id), isFalse);

      final limited = await repo.findSessionsMissingHeartRate(
        since: now.subtract(const Duration(days: 30)),
        limit: 2,
      );
      expect(limited.map((s) => s.id), [noData.id, failed.id]);
    });

    test('enrichment does not change daily totals or streak state', () async {
      await workouts.saveGoals(
        const GoalTargets(period: GoalPeriod.daily, target: 10),
      );
      final saved = await saveSession();
      final totalsBefore = await db.select(db.dailyTotals).getSingle();
      final streakBefore = await db.select(db.streakStates).getSingle();

      now = now.add(const Duration(hours: 1));
      await repo.markPending(saved);
      await repo.saveSummary(
        saved.id,
        summary(samples: [HeartRateSample(at: start, bpm: 130)]),
        'Apple Watch',
      );

      final totalsAfter = await db.select(db.dailyTotals).getSingle();
      final streakAfter = await db.select(db.streakStates).getSingle();
      expect(totalsAfter.totalReps, totalsBefore.totalReps);
      expect(totalsAfter.goalMet, totalsBefore.goalMet);
      expect(streakAfter.currentStreak, streakBefore.currentStreak);
      expect(streakAfter.longestStreak, streakBefore.longestStreak);

      final records = await workouts.watchRecentSessions().first;
      expect(records.single.heartRate, isNotNull);
      expect(records.single.heartRate!.averageBpm, 132);
      expect(records.single.startedAt, start);
      expect(records.single.durationSeconds, 240);
    });

    test(
      'clearAllImportedData removes summaries and samples but sessions',
      () async {
        final saved = await saveSession();
        await repo.markPending(saved);
        await repo.saveSummary(
          saved.id,
          summary(samples: [HeartRateSample(at: start, bpm: 130)]),
          'Apple Watch',
        );

        await repo.clearAllImportedData();

        expect(await db.select(db.sessionHeartRates).get(), isEmpty);
        expect(await db.select(db.heartRateSamples).get(), isEmpty);
        expect(await db.select(db.workoutSessions).get(), hasLength(1));
        final records = await workouts.watchRecentSessions().first;
        expect(records.single.heartRate, isNull);
      },
    );
  });
}
