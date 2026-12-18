import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/workout_export_controller.dart';
import 'package:pushup_tracker/features/health/data/workout_export_repository.dart';
import 'package:pushup_tracker/features/health/domain/workout_export_status.dart';

class _DelayedWriteFakeHealthService extends FakeHealthService {
  final writeGate = Completer<bool>();
  int activeWrites = 0;
  int maxConcurrentWrites = 0;

  @override
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  }) async {
    activeWrites++;
    if (activeWrites > maxConcurrentWrites) {
      maxConcurrentWrites = activeWrites;
    }
    writeCallCount++;
    lastWriteStart = start;
    lastWriteEnd = end;
    lastWriteSessionId = sessionId;
    try {
      await writeGate.future;
      return writeResult;
    } finally {
      activeWrites--;
    }
  }
}

void main() {
  group('WorkoutExportController', () {
    late AppDatabase db;
    late WorkoutRepository workouts;
    late WorkoutExportRepository repository;
    late FakeHealthService service;
    late WorkoutExportController controller;
    late DateTime now;
    bool enabled = true;
    bool writeWorkouts = true;
    final start = DateTime(2026, 12, 17, 9);
    final end = start.add(const Duration(minutes: 3));

    WorkoutExportController buildController({
      FakeHealthService? healthService,
      void Function(DateTime at)? onExported,
    }) {
      return WorkoutExportController(
        repository: repository,
        healthService: healthService ?? service,
        isEnabled: () => enabled,
        writeWorkouts: () => writeWorkouts,
        now: () => now,
        onExported: onExported,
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

    setUp(() async {
      now = DateTime(2026, 12, 17, 12);
      enabled = true;
      writeWorkouts = true;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      workouts = WorkoutRepository(db);
      await workouts.ensureDefaults();
      repository = WorkoutExportRepository(db, now: () => now);
      service = FakeHealthService();
      controller = buildController();
    });

    tearDown(() async {
      await db.close();
    });

    test('enqueue writes the saved session once and stores written', () async {
      final saved = await saveSession();
      final exportedAt = <DateTime>[];

      final c = buildController(onExported: exportedAt.add);
      expect(await c.enqueue(saved), isTrue);

      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.written);
      expect(entry.attempts, 1);
      expect(entry.exportedAt, now);
      expect(entry.lastError, isNull);
      expect(service.writeCallCount, 1);
      expect(service.lastWriteSessionId, saved.id);
      expect(service.lastWriteStart, start);
      expect(service.lastWriteEnd, end);
      expect(exportedAt, [now]);
    });

    test('retries and processDue never duplicate a written export', () async {
      final saved = await saveSession();
      await controller.enqueue(saved);
      expect(service.writeCallCount, 1);

      now = now.add(const Duration(days: 1));
      await controller.enqueue(saved);
      await controller.processDue();
      await controller.onAppStartup();
      await controller.onAppResume();

      expect(service.writeCallCount, 1);
      expect(
        (await repository.getEntry(saved.id))!.status,
        WorkoutExportStatus.written,
      );
    });

    test('disabled integration or toggle skips all export work', () async {
      final saved = await saveSession();

      enabled = false;
      expect(await controller.enqueue(saved), isFalse);
      await controller.processDue();
      await controller.onAppStartup();
      await controller.onAppResume();
      expect(await repository.getEntry(saved.id), isNull);
      expect(service.writeCallCount, 0);

      enabled = true;
      writeWorkouts = false;
      expect(await controller.enqueue(saved), isFalse);
      await controller.processDue();
      await controller.onAppStartup();
      await controller.onAppResume();
      expect(await repository.getEntry(saved.id), isNull);
      expect(service.writeCallCount, 0);
    });

    test('failed write schedules backoff and succeeds on retry', () async {
      final saved = await saveSession();
      service.writeResult = false;

      expect(await controller.enqueue(saved), isFalse);
      var entry = await repository.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.failed);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 1)));
      expect(entry.lastError, isNotNull);

      // Not due yet.
      now = now.add(const Duration(seconds: 30));
      expect(await controller.processDue(), 0);
      expect(service.writeCallCount, 1);

      service.writeResult = true;
      now = now.add(const Duration(seconds: 30));
      expect(await controller.processDue(), 1);
      entry = await repository.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.written);
      expect(entry.attempts, 2);
      expect(entry.exportedAt, now);
      expect(service.writeCallCount, 2);
      expect(service.lastWriteSessionId, saved.id);

      // Subsequent retries cannot resend a written row.
      now = now.add(const Duration(hours: 2));
      expect(await controller.processDue(), 0);
      expect(service.writeCallCount, 2);
    });

    test('exceptions from the platform are treated as failures', () async {
      final saved = await saveSession();
      final throwing = _ThrowingWriteHealthService();
      final c = buildController(healthService: throwing);

      expect(await c.enqueue(saved), isFalse);
      final entry = await repository.getEntry(saved.id);
      expect(entry!.status, WorkoutExportStatus.failed);
      expect(entry.attempts, 1);
      expect(entry.nextAttemptAt, now.add(const Duration(minutes: 1)));
    });

    test('app-resume trigger is debounced', () async {
      final saved = await saveSession();
      service.writeResult = false;
      await controller.enqueue(saved);

      now = now.add(const Duration(minutes: 2));
      await controller.onAppResume();
      expect(service.writeCallCount, 2);

      // Put the row back in the due queue for another retry.
      await repository.markPending(saved);
      final before = service.writeCallCount;
      now = now.add(const Duration(seconds: 30));
      await controller.onAppResume();
      expect(service.writeCallCount, before);

      now = now.add(const Duration(minutes: 3));
      await controller.onAppResume();
      expect(service.writeCallCount, before + 1);
    });

    test('startup retries only rows explicitly queued for export', () async {
      final queued = await saveSession();
      final legacy = await saveSession(
        startedAt: start.subtract(const Duration(days: 1)),
        endedAt: end.subtract(const Duration(days: 1)),
      );
      await repository.markPending(queued);

      await controller.onAppStartup();

      expect(service.writeCallCount, 1);
      expect(service.lastWriteSessionId, queued.id);
      expect(
        (await repository.getEntry(queued.id))!.status,
        WorkoutExportStatus.written,
      );
      expect(await repository.getEntry(legacy.id), isNull);
    });

    test(
      'concurrent export requests are serialized without duplicates',
      () async {
        final delayed = _DelayedWriteFakeHealthService();
        final c = buildController(healthService: delayed);
        final saved = await saveSession();

        final first = c.enqueue(saved);
        final second = c.enqueue(saved);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        delayed.writeGate.complete(true);
        final results = await Future.wait([first, second]);

        expect(results, [isTrue, isTrue]);
        expect(delayed.writeCallCount, 1);
        expect(delayed.maxConcurrentWrites, 1);
        expect(
          (await repository.getEntry(saved.id))!.status,
          WorkoutExportStatus.written,
        );
      },
    );

    test(
      'invalid workout window is skipped without a platform write',
      () async {
        final saved = await workouts.saveCompletedSession(
          startedAt: start,
          endedAt: start,
          repCount: 10,
        );

        expect(await controller.enqueue(saved), isFalse);

        final entry = await repository.getEntry(saved.id);
        expect(entry!.status, WorkoutExportStatus.skipped);
        expect(entry.nextAttemptAt, isNull);
        expect(service.writeCallCount, 0);
        expect(await repository.findDue(now: now), isEmpty);
      },
    );
  });
}

class _ThrowingWriteHealthService extends FakeHealthService {
  @override
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  }) async {
    writeCallCount++;
    throw StateError('platform exploded');
  }
}
