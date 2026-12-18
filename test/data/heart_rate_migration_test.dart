import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';
import 'package:pushup_tracker/features/health/domain/workout_export_status.dart';

/// Creates the schema v1 tables and seed rows, then sets `user_version = 1` so
/// opening [AppDatabase] exercises the real v1 → v2 upgrade path.
void _seedV1Database(dynamic db) {
  const statements = [
    '''
    CREATE TABLE workout_sessions (
      id TEXT NOT NULL,
      started_at INTEGER NOT NULL,
      ended_at INTEGER NOT NULL,
      rep_count INTEGER NOT NULL,
      duration_seconds INTEGER NOT NULL,
      status TEXT NOT NULL,
      notes TEXT NULL,
      PRIMARY KEY (id)
    )
    ''',
    '''
    CREATE TABLE daily_totals (
      date INTEGER NOT NULL,
      total_reps INTEGER NOT NULL,
      goal_met INTEGER NOT NULL,
      PRIMARY KEY (date)
    )
    ''',
    '''
    CREATE TABLE goals (
      id INTEGER NOT NULL,
      period TEXT NOT NULL,
      target INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      PRIMARY KEY (id)
    )
    ''',
    '''
    CREATE TABLE streak_states (
      id INTEGER NOT NULL,
      current_streak INTEGER NOT NULL,
      longest_streak INTEGER NOT NULL,
      last_counted_date INTEGER NULL,
      PRIMARY KEY (id)
    )
    ''',
    '''
    CREATE TABLE vacation_periods (
      id TEXT NOT NULL,
      start_date INTEGER NOT NULL,
      end_date INTEGER NULL,
      mode TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      PRIMARY KEY (id)
    )
    ''',
    '''
    CREATE TABLE app_settings (
      key TEXT NOT NULL,
      value TEXT NOT NULL,
      PRIMARY KEY (key)
    )
    ''',
    'CREATE INDEX idx_workout_sessions_started_at '
        'ON workout_sessions (started_at)',
    'CREATE INDEX idx_vacation_periods_start_date '
        'ON vacation_periods (start_date)',
  ];
  for (final statement in statements) {
    db.execute(statement);
  }

  final day = DateTime.utc(2026, 12, 14);
  final started = DateTime.utc(2026, 12, 14, 8);
  final ended = DateTime.utc(2026, 12, 14, 8, 3);
  int secs(DateTime value) => value.millisecondsSinceEpoch ~/ 1000;

  db.execute(
    'INSERT INTO workout_sessions '
    '(id, started_at, ended_at, rep_count, duration_seconds, status, notes) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      'session-1',
      secs(started),
      secs(ended),
      25,
      180,
      WorkoutSessionStatus.completed.name,
      null,
    ],
  );
  db.execute(
    'INSERT INTO daily_totals (date, total_reps, goal_met) VALUES (?, ?, ?)',
    [secs(day), 25, 1],
  );
  db.execute(
    'INSERT INTO goals (id, period, target, updated_at) VALUES (?, ?, ?, ?)',
    [1, 'daily', 20, secs(day)],
  );
  db.execute(
    'INSERT INTO streak_states '
    '(id, current_streak, longest_streak, last_counted_date) '
    'VALUES (?, ?, ?, ?)',
    [1, 4, 9, secs(day)],
  );
  db.userVersion = 1;
}

/// Adds the schema v2 heart-rate tables and rows to a v1-seeded database so
/// opening [AppDatabase] exercises the real v2 → v3 upgrade path.
void _seedV2Database(dynamic db) {
  _seedV1Database(db);
  const statements = [
    '''
    CREATE TABLE session_heart_rates (
      session_id TEXT NOT NULL REFERENCES workout_sessions (id) ON DELETE CASCADE,
      window_start INTEGER NOT NULL,
      window_end INTEGER NOT NULL,
      average_bpm INTEGER NULL,
      min_bpm INTEGER NULL,
      max_bpm INTEGER NULL,
      sample_count INTEGER NOT NULL DEFAULT 0,
      coverage_seconds INTEGER NOT NULL DEFAULT 0,
      source_names TEXT NULL,
      status TEXT NOT NULL,
      attempts INTEGER NOT NULL DEFAULT 0,
      next_attempt_at INTEGER NULL,
      fetched_at INTEGER NULL,
      last_error TEXT NULL,
      PRIMARY KEY (session_id)
    )
    ''',
    '''
    CREATE TABLE heart_rate_samples (
      id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
      session_id TEXT NOT NULL REFERENCES workout_sessions (id) ON DELETE CASCADE,
      timestamp INTEGER NOT NULL,
      bpm INTEGER NOT NULL,
      source_name TEXT NULL,
      device_model TEXT NULL,
      external_id TEXT NULL
    )
    ''',
    'CREATE INDEX idx_session_heart_rates_status_next_attempt '
        'ON session_heart_rates (status, next_attempt_at)',
    'CREATE INDEX idx_heart_rate_samples_session_time '
        'ON heart_rate_samples (session_id, timestamp)',
  ];
  for (final statement in statements) {
    db.execute(statement);
  }

  int secs(DateTime value) => value.millisecondsSinceEpoch ~/ 1000;
  final start = DateTime.utc(2026, 12, 14, 8);
  final end = DateTime.utc(2026, 12, 14, 8, 3);
  db.execute(
    'INSERT INTO session_heart_rates '
    '(session_id, window_start, window_end, average_bpm, min_bpm, max_bpm, '
    'sample_count, coverage_seconds, source_names, status, attempts, '
    'next_attempt_at, fetched_at, last_error) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    [
      'session-1',
      secs(start),
      secs(end),
      128,
      118,
      140,
      2,
      120,
      'Apple Watch',
      HeartRateSyncStatus.complete.name,
      0,
      null,
      secs(end),
      null,
    ],
  );
  db.execute(
    'INSERT INTO heart_rate_samples '
    '(session_id, timestamp, bpm, source_name, device_model, external_id) '
    'VALUES (?, ?, ?, ?, ?, ?)',
    [
      'session-1',
      secs(start.add(const Duration(seconds: 20))),
      120,
      'Apple Watch',
      'Watch',
      'sample-1',
    ],
  );
  db.userVersion = 2;
}

void main() {
  test(
    'v1 to v3 migration preserves sessions, totals, goals, and streaks',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(setup: _seedV1Database),
      );
      addTearDown(database.close);

      // Any query opens the database and triggers onUpgrade.
      final sessions = await database.select(database.workoutSessions).get();
      expect(sessions, hasLength(1));
      expect(sessions.single.id, 'session-1');
      expect(sessions.single.repCount, 25);
      expect(sessions.single.status, WorkoutSessionStatus.completed);

      final totals = await database.select(database.dailyTotals).get();
      expect(totals.single.totalReps, 25);
      expect(totals.single.goalMet, isTrue);

      final goals = await database.select(database.goals).get();
      expect(goals.single.period, 'daily');
      expect(goals.single.target, 20);

      final streaks = await database.select(database.streakStates).get();
      expect(streaks.single.currentStreak, 4);
      expect(streaks.single.longestStreak, 9);

      // New v2 tables exist and accept rows referencing the migrated session.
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
    },
  );

  test(
    'v2 to v3 migration preserves heart-rate data and adds workout exports',
    () async {
      final database = AppDatabase.forTesting(
        NativeDatabase.memory(setup: _seedV2Database),
      );
      addTearDown(database.close);

      final sessions = await database.select(database.workoutSessions).get();
      expect(sessions, hasLength(1));
      expect(sessions.single.id, 'session-1');

      final heartRates = await database
          .select(database.sessionHeartRates)
          .get();
      expect(heartRates, hasLength(1));
      expect(heartRates.single.status, HeartRateSyncStatus.complete);
      expect(heartRates.single.averageBpm, 128);
      expect(heartRates.single.sourceNames, 'Apple Watch');

      final samples = await database.select(database.heartRateSamples).get();
      expect(samples, hasLength(1));
      expect(samples.single.bpm, 120);
      expect(samples.single.externalId, 'sample-1');

      expect(
        await database.select(database.sessionWorkoutExports).get(),
        isEmpty,
      );
      await database
          .into(database.sessionWorkoutExports)
          .insert(
            SessionWorkoutExportsCompanion.insert(
              sessionId: 'session-1',
              status: WorkoutExportStatus.failed,
              attempts: const Value(1),
              lastError: const Value('Temporary'),
            ),
          );
      final export = await database
          .select(database.sessionWorkoutExports)
          .getSingle();
      expect(export.status, WorkoutExportStatus.failed);
      expect(export.attempts, 1);
      expect(export.lastError, 'Temporary');
    },
  );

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
