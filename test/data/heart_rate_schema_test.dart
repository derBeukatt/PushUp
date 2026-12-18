import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';
import 'package:pushup_tracker/features/health/domain/workout_export_status.dart';

void main() {
  test('fresh database includes health tables and foreign keys', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await database
        .into(database.workoutSessions)
        .insert(
          WorkoutSessionsCompanion.insert(
            id: 'session-1',
            startedAt: DateTime.utc(2026, 12, 14, 8),
            endedAt: DateTime.utc(2026, 12, 14, 8, 3),
            repCount: 20,
            durationSeconds: 180,
            status: WorkoutSessionStatus.completed,
          ),
        );
    await database
        .into(database.sessionHeartRates)
        .insert(
          SessionHeartRatesCompanion.insert(
            sessionId: 'session-1',
            windowStart: DateTime.utc(2026, 12, 14, 8),
            windowEnd: DateTime.utc(2026, 12, 14, 8, 3),
            status: HeartRateSyncStatus.complete,
          ),
        );
    await database
        .into(database.heartRateSamples)
        .insert(
          HeartRateSamplesCompanion.insert(
            sessionId: 'session-1',
            timestamp: DateTime.utc(2026, 12, 14, 8, 1),
            bpm: 128,
          ),
        );
    await database
        .into(database.sessionWorkoutExports)
        .insert(
          SessionWorkoutExportsCompanion.insert(
            sessionId: 'session-1',
            status: WorkoutExportStatus.pending,
          ),
        );

    expect(
      await database.select(database.sessionHeartRates).get(),
      hasLength(1),
    );
    expect(
      await database.select(database.heartRateSamples).get(),
      hasLength(1),
    );
    expect(
      await database.select(database.sessionWorkoutExports).get(),
      hasLength(1),
    );
  });

  test(
    'deleting a session cascades to heart-rate, sample and export rows',
    () async {
      final database = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(database.close);

      await database
          .into(database.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'session-1',
              startedAt: DateTime.utc(2026, 12, 14, 8),
              endedAt: DateTime.utc(2026, 12, 14, 8, 3),
              repCount: 20,
              durationSeconds: 180,
              status: WorkoutSessionStatus.completed,
            ),
          );
      await database
          .into(database.sessionHeartRates)
          .insert(
            SessionHeartRatesCompanion.insert(
              sessionId: 'session-1',
              windowStart: DateTime.utc(2026, 12, 14, 8),
              windowEnd: DateTime.utc(2026, 12, 14, 8, 3),
              status: HeartRateSyncStatus.complete,
            ),
          );
      await database
          .into(database.heartRateSamples)
          .insert(
            HeartRateSamplesCompanion.insert(
              sessionId: 'session-1',
              timestamp: DateTime.utc(2026, 12, 14, 8, 1),
              bpm: 128,
            ),
          );
      await database
          .into(database.sessionWorkoutExports)
          .insert(
            SessionWorkoutExportsCompanion.insert(
              sessionId: 'session-1',
              status: WorkoutExportStatus.written,
            ),
          );

      await (database.delete(
        database.workoutSessions,
      )..where((t) => t.id.equals('session-1'))).go();

      expect(await database.select(database.sessionHeartRates).get(), isEmpty);
      expect(await database.select(database.heartRateSamples).get(), isEmpty);
      expect(
        await database.select(database.sessionWorkoutExports).get(),
        isEmpty,
      );
    },
  );
}
