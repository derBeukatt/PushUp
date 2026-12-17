import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service.dart';
import 'package:pushup_tracker/features/health/data/heart_rate_sync_controller.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';

class _DelayedFakeHealthService extends FakeHealthService {
  Completer<void> firstReadGate = Completer<void>();
  int activeReads = 0;
  int maxConcurrentReads = 0;

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    activeReads++;
    if (activeReads > maxConcurrentReads) {
      maxConcurrentReads = activeReads;
    }
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    final first = readCallCount == 1;
    try {
      if (first) await firstReadGate.future;
      if (first) {
        // Give the second queued read a chance to (incorrectly) overlap.
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return HeartRateReadResult(
        status: HeartRateReadStatus.success,
        samples: [
          HeartRateSample(
            at: start.add(const Duration(seconds: 10)),
            bpm: 120,
            sourceName: 'Watch',
          ),
          HeartRateSample(
            at: start.add(const Duration(seconds: 40)),
            bpm: 140,
            sourceName: 'Watch',
          ),
        ],
      );
    } finally {
      activeReads--;
    }
  }
}

void main() {
  group('HeartRateSyncController', () {
    late AppDatabase db;
    late WorkoutRepository workouts;
    late SessionHealthRepository repository;
    late FakeHealthService service;
    late HeartRateSyncController controller;
    late DateTime now;
    bool enabled = true;
    bool readHeartRate = true;
    int backfillDays = 30;
    final start = DateTime(2026, 12, 17, 9);
    final end = start.add(const Duration(minutes: 3));

    HeartRateSyncController buildController({
      FakeHealthService? healthService,
      void Function(DateTime at)? onSynced,
    }) {
      return HeartRateSyncController(
        repository: repository,
        healthService: healthService ?? service,
        isEnabled: () => enabled,
        readHeartRateEnabled: () => readHeartRate,
        backfillDays: () => backfillDays,
        now: () => now,
        onSynced: onSynced,
      );
    }

    Future<SavedWorkoutSession> saveSession({
      DateTime? startedAt,
      DateTime? endedAt,
    }) {
      return workouts.saveCompletedSession(
        startedAt: startedAt ?? start,
        endedAt: endedAt ?? end,
        repCount: 20,
      );
    }

    List<HeartRateSample> samplesFor(DateTime windowStart) => [
      HeartRateSample(
        at: windowStart.add(const Duration(seconds: 10)),
        bpm: 120,
        sourceName: 'Watch',
        deviceModel: 'Watch',
        uuid: 's1',
      ),
      HeartRateSample(
        at: windowStart.add(const Duration(seconds: 40)),
        bpm: 140,
        sourceName: 'Watch',
        deviceModel: 'Watch',
        uuid: 's2',
      ),
      HeartRateSample(
        at: windowStart.add(const Duration(seconds: 70)),
        bpm: 160,
        sourceName: 'Watch',
        deviceModel: 'Watch',
        uuid: 's3',
      ),
    ];

    setUp(() async {
      now = DateTime(2026, 12, 17, 12);
      enabled = true;
      readHeartRate = true;
      backfillDays = 30;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      workouts = WorkoutRepository(db);
      await workouts.ensureDefaults();
      repository = SessionHealthRepository(db, now: () => now);
      service = FakeHealthService();
      controller = buildController();
    });

    tearDown(() async {
      await db.close();
    });

    test('enqueue completes a workout with an aggregated summary', () async {
      final saved = await saveSession();
      service.setSamples(samplesFor(start));
      var syncedAt = <DateTime>[];

      final c = buildController(onSynced: syncedAt.add);
      await c.enqueue(saved);

      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.complete);
      expect(entry.attempts, 0);
      expect(entry.nextAttemptAt, isNull);
      expect(entry.fetchedAt, now);

      final summary = await repository.watchSummary(saved.id).first;
      expect(summary, isNotNull);
      expect(summary!.sampleCount, 3);
      expect(summary.minBpm, 120);
      expect(summary.maxBpm, 160);
      expect(summary.averageBpm, 145);
      expect(summary.sourceNames, {'Apple Watch'});
      expect(summary.samples, hasLength(3));
      expect(syncedAt, [now]);

      expect(service.readCallCount, 1);
      expect(service.lastReadStart, start);
      expect(service.lastReadEnd, end);
    });

    test('success with zero in-window samples saves no-data', () async {
      final saved = await saveSession();
      service.setSamples([
        HeartRateSample(
          at: start.subtract(const Duration(seconds: 1)),
          bpm: 130,
        ),
      ]);

      await controller.enqueue(saved);

      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.noData);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(hours: 1)));
      expect(await repository.watchSummary(saved.id).first, isNull);
    });

    test('no-data retries follow 1h/6h/24h and then stop', () async {
      final saved = await saveSession();
      service.readResult = const HeartRateReadResult(
        status: HeartRateReadStatus.noData,
      );

      await controller.enqueue(saved);
      var entry = await repository.getEntry(saved.id);
      expect(entry!.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(hours: 1)));

      // Before the scheduled time nothing runs.
      now = now.add(const Duration(minutes: 30));
      expect(await controller.processDue(), 0);
      expect(service.readCallCount, 1);

      now = now.add(const Duration(minutes: 30));
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.attempts, 2);
      expect(entry.nextAttemptAt, now.add(const Duration(hours: 6)));

      now = now.add(const Duration(hours: 6));
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.attempts, 3);
      expect(entry.nextAttemptAt, now.add(const Duration(hours: 24)));

      now = now.add(const Duration(hours: 24));
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.noData);
      expect(entry.attempts, 4);
      expect(entry.nextAttemptAt, isNull);
      expect(service.readCallCount, 4);

      // Exhausted no-data is never picked up again automatically.
      now = now.add(const Duration(days: 2));
      expect(await controller.processDue(), 0);
      expect(await controller.backfill(), 0);
      expect(service.readCallCount, 4);
    });

    test(
      'permission denied does not timer-retry and resumes after grant',
      () async {
        final saved = await saveSession();
        service.readAccess = HealthReadAccess.denied;
        service.setSamples(samplesFor(start));

        await controller.enqueue(saved);
        var entry = await repository.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.permissionDenied);
        expect(entry.nextAttemptAt, isNull);
        expect(service.readCallCount, 0);

        // Even when time passes, processDue does not schedule or read denied rows.
        now = now.add(const Duration(days: 1));
        expect(await controller.processDue(), 0);
        expect(service.readCallCount, 0);

        // Once access is granted, a foreground trigger retries the row.
        service.readAccess = HealthReadAccess.granted;
        expect(await controller.processDue(), 1);
        entry = await repository.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.complete);
        expect(service.readCallCount, 1);
      },
    );

    test('platform permissionDenied result stores denied state', () async {
      final saved = await saveSession();
      service.readResult = const HeartRateReadResult(
        status: HeartRateReadStatus.permissionDenied,
      );

      await controller.enqueue(saved);

      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.permissionDenied);
      expect(entry.nextAttemptAt, isNull);
    });

    test(
      'unavailable platform saves unavailable without timer retry',
      () async {
        final saved = await saveSession();
        service.availability = HealthAvailability.unavailable;
        service.setSamples(samplesFor(start));

        await controller.enqueue(saved);
        var entry = await repository.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.unavailable);
        expect(entry.nextAttemptAt, isNull);
        expect(service.readCallCount, 0);

        now = now.add(const Duration(hours: 2));
        expect(await controller.processDue(), 0);
        expect(service.readCallCount, 0);

        service.availability = HealthAvailability.available;
        expect(await controller.processDue(), 1);
        entry = await repository.getEntry(saved.id);
        expect(entry!.status, HeartRateSyncStatus.complete);
      },
    );

    test('transient failures schedule exponential backoff', () async {
      final saved = await saveSession();
      service.readResult = const HeartRateReadResult(
        status: HeartRateReadStatus.error,
        message: 'Boom',
      );

      await controller.enqueue(saved);
      var entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.failed);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 1)));
      expect(entry.lastError, 'Boom');

      now = now.add(const Duration(minutes: 1));
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.attempts, 2);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 5)));

      now = now.add(const Duration(minutes: 5));
      service.readResult = const HeartRateReadResult(
        status: HeartRateReadStatus.deviceLocked,
      );
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.failed);
      expect(entry.attempts, 3);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 15)));
      expect(entry.lastError, contains('Unlock'));
    });

    test(
      'backfill picks up sessions with no row newest first within window',
      () async {
        final old = await saveSession(
          startedAt: start.subtract(const Duration(days: 40)),
          endedAt: end.subtract(const Duration(days: 40)),
        );
        final older = await saveSession(
          startedAt: start.subtract(const Duration(hours: 3)),
          endedAt: end.subtract(const Duration(hours: 3)),
        );
        final newer = await saveSession(
          startedAt: start.subtract(const Duration(hours: 1)),
          endedAt: end.subtract(const Duration(hours: 1)),
        );
        final aware = _WindowAwareFakeHealthService();
        final c = buildController(healthService: aware);

        var progress = <(int, int)>[];
        final processed = await c.backfill(
          onProgress: (done, total) => progress.add((done, total)),
        );

        expect(processed, 2);
        expect(progress, [(1, 2), (2, 2)]);
        expect(aware.readCallCount, 2);
        // Newest first: the newer session is read first.
        expect(aware.readStarts, [
          start.subtract(const Duration(hours: 1)),
          start.subtract(const Duration(hours: 3)),
        ]);
        expect(
          (await repository.getEntry(newer.id))!.status,
          HeartRateSyncStatus.complete,
        );
        expect(
          (await repository.getEntry(older.id))!.status,
          HeartRateSyncStatus.complete,
        );
        expect(await repository.getEntry(old.id), isNull);

        // Already-complete rows are skipped on subsequent backfills.
        expect(await c.backfill(), 0);
        expect(aware.readCallCount, 2);
      },
    );

    test(
      'backfill force retries denied rows after access is granted',
      () async {
        final saved = await saveSession();
        service.readAccess = HealthReadAccess.denied;
        await controller.enqueue(saved);
        expect(
          (await repository.getEntry(saved.id))!.status,
          HeartRateSyncStatus.permissionDenied,
        );

        service.readAccess = HealthReadAccess.granted;
        service.setSamples(samplesFor(start));
        expect(await controller.backfill(force: true), 1);
        expect(
          (await repository.getEntry(saved.id))!.status,
          HeartRateSyncStatus.complete,
        );
      },
    );

    test('single-flight guard prevents concurrent platform reads', () async {
      final delayed = _DelayedFakeHealthService();
      final c = buildController(healthService: delayed);
      final first = await saveSession();
      final second = await saveSession();

      final enqueueFirst = c.enqueue(first);
      final enqueueSecond = c.enqueue(second);
      // Let the first read enter its gate, then release it.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      delayed.firstReadGate.complete();
      await Future.wait([enqueueFirst, enqueueSecond]);

      expect(delayed.readCallCount, 2);
      expect(delayed.maxConcurrentReads, 1);
      expect(
        (await repository.getEntry(first.id))!.status,
        HeartRateSyncStatus.complete,
      );
      expect(
        (await repository.getEntry(second.id))!.status,
        HeartRateSyncStatus.complete,
      );
    });

    test('app-resume trigger is debounced to the policy interval', () async {
      final first = await saveSession();
      service.setSamples(samplesFor(start));

      await controller.onAppResume();
      expect(service.readCallCount, 1);
      expect(
        (await repository.getEntry(first.id))!.status,
        HeartRateSyncStatus.complete,
      );

      // A new session appears within the debounce window; triggers do nothing.
      final second = await saveSession();
      now = now.add(const Duration(minutes: 1));
      await controller.onAppResume();
      expect(service.readCallCount, 1);
      expect(await repository.getEntry(second.id), isNull);

      // After the debounce window the resume trigger scans and completes it.
      now = now.add(const Duration(minutes: 3));
      await controller.onAppResume();
      expect(service.readCallCount, 2);
      expect(
        (await repository.getEntry(second.id))!.status,
        HeartRateSyncStatus.complete,
      );
    });

    test(
      'startup trigger processes due retries and missing-row sessions',
      () async {
        final missing = await saveSession();
        final failed = await saveSession();
        await repository.markPending(failed);
        await repository.saveFailure(
          failed.id,
          'Temporary',
          nextAttemptAt: now.subtract(const Duration(minutes: 1)),
          attempts: 1,
        );
        service.setSamples(samplesFor(start));

        await controller.onAppStartup();

        expect(service.readCallCount, 2);
        expect(
          (await repository.getEntry(missing.id))!.status,
          HeartRateSyncStatus.complete,
        );
        expect(
          (await repository.getEntry(failed.id))!.status,
          HeartRateSyncStatus.complete,
        );
      },
    );

    test(
      'disabled integration skips enqueue, due, and backfill work',
      () async {
        final saved = await saveSession();

        enabled = false;
        await controller.enqueue(saved);
        expect(await repository.getEntry(saved.id), isNull);
        expect(await controller.processDue(), 0);
        expect(await controller.backfill(), 0);
        await controller.onAppStartup();
        await controller.onAppResume();
        expect(service.readCallCount, 0);

        enabled = true;
        readHeartRate = false;
        await controller.enqueue(saved);
        expect(await repository.getEntry(saved.id), isNull);
        expect(await controller.processDue(), 0);
        expect(await controller.backfill(), 0);
        expect(service.readCallCount, 0);
      },
    );

    test('read exceptions are treated as transient failures', () async {
      final failing = _ThrowingFakeHealthService();
      final c = buildController(healthService: failing);
      final saved = await saveSession();

      await c.enqueue(saved);

      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, HeartRateSyncStatus.failed);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 1)));
    });
  });
}

class _WindowAwareFakeHealthService extends FakeHealthService {
  final List<DateTime> readStarts = [];

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    readStarts.add(start);
    return HeartRateReadResult(
      status: HeartRateReadStatus.success,
      samples: [
        HeartRateSample(
          at: start.add(const Duration(seconds: 10)),
          bpm: 120,
          sourceName: 'Watch',
        ),
        HeartRateSample(
          at: start.add(const Duration(seconds: 40)),
          bpm: 140,
          sourceName: 'Watch',
        ),
      ],
    );
  }
}

class _ThrowingFakeHealthService extends FakeHealthService {
  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    readCallCount++;
    throw StateError('platform exploded');
  }
}
