import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../domain/models/enums.dart';
import '../../features/health/domain/heart_rate_sync_status.dart';
import '../../features/health/domain/workout_export_status.dart';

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

/// One heart-rate sync/summary row per saved workout.
///
/// A session can exist without a row (integration was off or the session
/// predates the feature); backfill creates rows lazily.
@TableIndex(
  name: 'idx_session_heart_rates_status_next_attempt',
  columns: {#status, #nextAttemptAt},
)
@DataClassName('SessionHeartRateRow')
class SessionHeartRates extends Table {
  TextColumn get sessionId =>
      text().references(WorkoutSessions, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get windowStart => dateTime()();
  DateTimeColumn get windowEnd => dateTime()();
  IntColumn get averageBpm => integer().nullable()();
  IntColumn get minBpm => integer().nullable()();
  IntColumn get maxBpm => integer().nullable()();
  IntColumn get sampleCount => integer().withDefault(const Constant(0))();
  IntColumn get coverageSeconds => integer().withDefault(const Constant(0))();
  TextColumn get sourceNames => text().nullable()();
  TextColumn get status => textEnum<HeartRateSyncStatus>()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  DateTimeColumn get fetchedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {sessionId};
}

/// Downsampled heart-rate series (at most ~120 points per workout).
@TableIndex(
  name: 'idx_heart_rate_samples_session_time',
  columns: {#sessionId, #timestamp},
)
@DataClassName('HeartRateSampleRow')
class HeartRateSamples extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get sessionId =>
      text().references(WorkoutSessions, #id, onDelete: KeyAction.cascade)();
  DateTimeColumn get timestamp => dateTime()();
  IntColumn get bpm => integer()();
  TextColumn get sourceName => text().nullable()();
  TextColumn get deviceModel => text().nullable()();
  TextColumn get externalId => text().nullable()();
}

/// Idempotent export bookkeeping for completed workouts written back to the
/// health platform. One row per attempted workout; existing rows are promoted
/// to `written` after a successful platform write.
@TableIndex(
  name: 'idx_session_workout_exports_status_next_attempt',
  columns: {#status, #nextAttemptAt},
)
@DataClassName('SessionWorkoutExportRow')
class SessionWorkoutExports extends Table {
  TextColumn get sessionId =>
      text().references(WorkoutSessions, #id, onDelete: KeyAction.cascade)();
  TextColumn get status => textEnum<WorkoutExportStatus>()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  DateTimeColumn get exportedAt => dateTime().nullable()();
  TextColumn get lastError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {sessionId};
}

@DriftDatabase(
  tables: [
    WorkoutSessions,
    DailyTotals,
    Goals,
    StreakStates,
    VacationPeriods,
    AppSettings,
    SessionHeartRates,
    HeartRateSamples,
    SessionWorkoutExports,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(driftDatabase(name: 'pushup_tracker'));

  /// Used by tests to open an in-memory or custom database.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 3;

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
      if (from < 2) {
        await migrator.createTable(sessionHeartRates);
        await migrator.createTable(heartRateSamples);
        await migrator.createIndex(idxSessionHeartRatesStatusNextAttempt);
        await migrator.createIndex(idxHeartRateSamplesSessionTime);
      }
      if (from < 3) {
        await migrator.createTable(sessionWorkoutExports);
        await migrator.createIndex(idxSessionWorkoutExportsStatusNextAttempt);
      }
    },
  );
}
