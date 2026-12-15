import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../domain/models/enums.dart';

part 'app_database.g.dart';

/// A completed (or explicitly discarded) push-up workout.
@TableIndex(name: 'idx_workout_sessions_started_at', columns: {#startedAt})
class WorkoutSessions extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime()();
  IntColumn get repCount => integer()();
  IntColumn get durationSeconds => integer()();
  TextColumn get status => textEnum<WorkoutSessionStatus>()();
  TextColumn get notes => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Materialized per-day totals used by the dashboard and streak calculator.
///
/// The `date` value is always normalized to local midnight before writing.
class DailyTotals extends Table {
  DateTimeColumn get date => dateTime()();
  IntColumn get totalReps => integer()();
  BoolColumn get goalMet => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {date};
}

/// Singleton row (`id = 1`) holding the user's active goal.
///
/// [period] is one of: 'daily', 'weekly', 'monthly'. A missing row means no
/// goal is configured.
class Goals extends Table {
  IntColumn get id => integer()();
  TextColumn get period => text()();
  IntColumn get target => integer()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Singleton row (`id = 1`) holding streak information.
class StreakStates extends Table {
  IntColumn get id => integer()();
  IntColumn get currentStreak => integer()();
  IntColumn get longestStreak => integer()();
  DateTimeColumn get lastCountedDate => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A date range in which daily streak evaluation is paused.
///
/// A `null` [endDate] means the mode stays active until the user turns it off.
@TableIndex(name: 'idx_vacation_periods_start_date', columns: {#startDate})
class VacationPeriods extends Table {
  TextColumn get id => text()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime().nullable()();
  TextColumn get mode => textEnum<VacationMode>()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Small key/value store for preferences that don't need their own table.
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [
    WorkoutSessions,
    DailyTotals,
    Goals,
    StreakStates,
    VacationPeriods,
    AppSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'pushup_tracker'));

  /// Used by tests to open an in-memory or custom database.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
    onUpgrade: (migrator, from, to) async {
      // Schema migrations are added here as the app evolves. Keeping the
      // switch explicit makes each upgrade step easy to audit.
      switch (from) {
        default:
          break;
      }
    },
  );
}
