import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';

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

void main() {
  test(
    'v1 to v2 migration preserves sessions, totals, goals, and streaks',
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

      expect(
        await database.select(database.sessionHeartRates).get(),
        hasLength(1),
      );
      expect(
        await database.select(database.heartRateSamples).get(),
        hasLength(1),
      );
    },
  );

  test('deleting a session cascades to heart-rate rows and samples', () async {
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

    await (database.delete(
      database.workoutSessions,
    )..where((t) => t.id.equals('session-1'))).go();

    expect(await database.select(database.sessionHeartRates).get(), isEmpty);
    expect(await database.select(database.heartRateSamples).get(), isEmpty);
  });
}
