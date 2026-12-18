import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/date_range.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/goal_targets.dart';
import '../../domain/models/local_date.dart';
import '../../domain/models/streak_result.dart';
import '../../domain/models/vacation_period.dart' as domain;
import '../../domain/models/workout_session_record.dart';
import '../../domain/services/goal_progress_calculator.dart';
import '../../domain/services/streak_calculator.dart';
import '../../domain/models/goal_progress.dart';
import '../../domain/services/vacation_calendar.dart' as domain;
import '../../features/health/data/session_health_repository.dart';
import '../db/app_database.dart';

/// No goal is configured by default; the user sets one explicitly.
const defaultGoalTargets = GoalTargets.none();

class DashboardData {
  const DashboardData({
    required this.today,
    required this.goals,
    required this.todayTotal,
    required this.weekTotal,
    required this.monthTotal,
    required this.streak,
    required this.activeVacation,
    required this.recentSessions,
    required this.goalProgress,
  });

  final LocalDate today;
  final GoalTargets goals;
  final int todayTotal;
  final int weekTotal;
  final int monthTotal;
  final StreakResult streak;
  final domain.VacationPeriod? activeVacation;
  final List<WorkoutSessionRecord> recentSessions;
  final GoalProgress? goalProgress;
}

class DailyTotalPoint {
  const DailyTotalPoint({required this.date, required this.total});
  final LocalDate date;
  final int total;
}

class WorkoutRepository {
  WorkoutRepository(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final Uuid _uuid;

  static const _singletonId = 1;

  Future<void> ensureDefaults() async {
    await _db.transaction(() async {
      final existingGoals = await (_db.select(
        _db.goals,
      )..where((t) => t.id.equals(_singletonId))).getSingleOrNull();
      if (existingGoals == null) {
        // No goal is configured by default. The row is created lazily when the
        // user sets a goal. Keep this as a no-op so fresh installs start with
        // no active goal.
      }

      final existingStreak = await (_db.select(
        _db.streakStates,
      )..where((t) => t.id.equals(_singletonId))).getSingleOrNull();
      if (existingStreak == null) {
        await _db
            .into(_db.streakStates)
            .insert(
              const StreakStatesCompanion(
                id: Value(_singletonId),
                currentStreak: Value(0),
                longestStreak: Value(0),
                lastCountedDate: Value(null),
              ),
            );
      }
    });
  }

  GoalTargets _goalsFromRow(Goal? row) {
    if (row == null) return defaultGoalTargets;
    final period = GoalPeriod.values.where((p) => p.name == row.period).firstOrNull;
    if (period == null || row.target < 1) return defaultGoalTargets;
    return GoalTargets(period: period, target: row.target);
  }

  Stream<GoalTargets> watchGoals() {
    final query = _db.select(_db.goals)
      ..where((t) => t.id.equals(_singletonId));
    return query.watchSingleOrNull().map(_goalsFromRow);
  }

  Future<GoalTargets> getGoals() async {
    final row = await (_db.select(
      _db.goals,
    )..where((t) => t.id.equals(_singletonId))).getSingleOrNull();
    return _goalsFromRow(row);
  }

  Future<void> saveGoals(GoalTargets goals) async {
    await _db.transaction(() async {
      if (!goals.isSet) {
        await (_db.delete(_db.goals)..where((t) => t.id.equals(_singletonId))).go();
      } else {
        await _db
            .into(_db.goals)
            .insertOnConflictUpdate(
              GoalsCompanion.insert(
                id: const Value(_singletonId),
                period: goals.period!.name,
                target: goals.target!,
                updatedAt: DateTime.now(),
              ),
            );
      }
      await _recomputeStreak();
    });
  }

  WorkoutSessionRecord _mapSession(
    WorkoutSession row,
    SessionHeartRateRow? health,
  ) {
    return WorkoutSessionRecord(
      id: row.id,
      completedAt: row.endedAt,
      repCount: row.repCount,
      status: row.status,
      startedAt: row.startedAt,
      durationSeconds: row.durationSeconds,
      heartRate: health == null ? null : heartRateSummaryFromRow(health),
      heartRateStatus: health?.status,
    );
  }

  Stream<List<WorkoutSessionRecord>> watchRecentSessions({int limit = 20}) {
    final query =
        _db.select(_db.workoutSessions).join([
            leftOuterJoin(
              _db.sessionHeartRates,
              _db.sessionHeartRates.sessionId.equalsExp(_db.workoutSessions.id),
            ),
          ])
          ..where(
            _db.workoutSessions.status.equalsValue(
              WorkoutSessionStatus.completed,
            ),
          )
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)])
          ..limit(limit);
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => _mapSession(
              r.readTable(_db.workoutSessions),
              r.readTableOrNull(_db.sessionHeartRates),
            ),
          )
          .toList(),
    );
  }

  Stream<List<domain.VacationPeriod>> watchVacationPeriods() {
    final query = _db.select(_db.vacationPeriods)
      ..orderBy([(t) => OrderingTerm.desc(t.startDate)]);
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => domain.VacationPeriod(
              startDate: LocalDate.fromDateTime(r.startDate),
              endDate: r.endDate == null
                  ? null
                  : LocalDate.fromDateTime(r.endDate!),
              mode: r.mode,
            ),
          )
          .toList(),
    );
  }

  /// Adds a vacation/sickness period after validating against existing ones.
  ///
  /// Overlapping or adjacent periods with the same mode are merged; overlaps
  /// with a different mode are rejected via [VacationPeriodConflict].
  Future<void> addVacationPeriod(domain.VacationPeriod period) async {
    final existing = await _allVacations();
    // Validates same-mode merging and rejects different-mode overlaps.
    final merged = domain.VacationCalendar([...existing, period]).periods;

    final toReplace = <domain.VacationPeriod>[];
    for (final p in existing) {
      if (merged.any((m) => p.overlaps(m) || p.isAdjacentTo(m))) {
        toReplace.add(p);
      }
    }

    await _db.transaction(() async {
      for (final old in toReplace) {
        await (_db.delete(
          _db.vacationPeriods,
        )..where((t) => t.startDate.equals(old.startDate.toDateTime()))).go();
      }
      // Insert the merged version(s) that touch the new period. When nothing
      // merged, this is just the incoming period.
      final additions = merged
          .where((m) => m.overlaps(period) || m.isAdjacentTo(period))
          .toList();
      if (additions.isEmpty) additions.add(period);
      for (final p in additions) {
        await _db
            .into(_db.vacationPeriods)
            .insert(
              VacationPeriodsCompanion.insert(
                id: _uuid.v4(),
                startDate: p.startDate.toDateTime(),
                endDate: p.endDate == null
                    ? const Value(null)
                    : Value(p.endDate!.toDateTime()),
                mode: p.mode,
                createdAt: DateTime.now(),
              ),
            );
      }
      await _recomputeStreak();
    });
  }

  /// Ends all currently open-ended vacation/sickness periods at [endDate].
  Future<void> endVacationPeriods({required LocalDate endDate}) async {
    await _db.transaction(() async {
      final open = await (_db.select(
        _db.vacationPeriods,
      )..where((t) => t.endDate.isNull())).get();
      for (final row in open) {
        final start = LocalDate.fromDateTime(row.startDate);
        final end = endDate.isBefore(start) ? start : endDate;
        await (_db.update(_db.vacationPeriods)
              ..where((t) => t.id.equals(row.id)))
            .write(VacationPeriodsCompanion(endDate: Value(end.toDateTime())));
      }
      await _recomputeStreak();
    });
  }

  Future<void> deleteVacationPeriod(String id) async {
    await (_db.delete(_db.vacationPeriods)..where((t) => t.id.equals(id))).go();
    await _recomputeStreak();
  }

  /// Generic preference access backed by the `app_settings` table.
  Future<String?> getSetting(String key) async {
    final row = await (_db.select(
      _db.appSettings,
    )..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Stream<String?> watchSetting(String key) {
    final query = _db.select(_db.appSettings)..where((t) => t.key.equals(key));
    return query.watchSingleOrNull().map((r) => r?.value);
  }

  Future<void> saveSetting(String key, String value) async {
    await _db
        .into(_db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion(key: Value(key), value: Value(value)),
        );
  }

  /// Last [days] days of totals (inclusive of today), oldest first.
  Stream<List<DailyTotalPoint>> watchDailyTotals({int days = 7}) {
    final trigger = _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.workoutSessions, _db.dailyTotals},
        )
        .watch();
    return trigger.asyncMap((_) async {
      final today = LocalDate.fromDateTime(DateTime.now());
      final start = today.addDays(-(days - 1));
      final sessions = await _allCompletedSessions();
      final byDay = <LocalDate, int>{};
      for (final s in sessions) {
        if (!s.countsTowardProgress) continue;
        byDay.update(
          s.localDate,
          (v) => v + s.repCount,
          ifAbsent: () => s.repCount,
        );
      }
      final points = <DailyTotalPoint>[];
      for (var d = start; d.isOnOrBefore(today); d = d.addDays(1)) {
        points.add(DailyTotalPoint(date: d, total: byDay[d] ?? 0));
      }
      return points;
    });
  }

  Stream<DashboardData> watchDashboard() {
    // Recompute on any relevant table change by watching a trigger stream.
    final trigger = _db
        .customSelect(
          'SELECT 1',
          readsFrom: {
            _db.workoutSessions,
            _db.dailyTotals,
            _db.goals,
            _db.streakStates,
            _db.vacationPeriods,
          },
        )
        .watch();
    return trigger.asyncMap((_) => _loadDashboard());
  }

  Future<DashboardData> _loadDashboard() async {
    final today = LocalDate.fromDateTime(DateTime.now());
    final goals = await getGoals();
    final sessions = await _allCompletedSessions();
    final vacations = await _allVacations();
    final streakRow = await (_db.select(
      _db.streakStates,
    )..where((t) => t.id.equals(_singletonId))).getSingleOrNull();
    final previousLongest = streakRow?.longestStreak ?? 0;

    const calculator = GoalProgressCalculator();
    final totalsByDay = <LocalDate, int>{};
    for (final s in sessions) {
      if (!s.countsTowardProgress) continue;
      totalsByDay.update(
        s.localDate,
        (v) => v + s.repCount,
        ifAbsent: () => s.repCount,
      );
    }

    final todayTotal = totalsByDay[today] ?? 0;
    final weekRange = DateRange(
      start: today.isoWeekStart,
      end: today.isoWeekEnd,
    );
    final monthRange = DateRange(start: today.monthStart, end: today.monthEnd);
    final weekTotal = calculator.totalForRange(
      range: weekRange,
      sessions: sessions,
    );
    final monthTotal = calculator.totalForRange(
      range: monthRange,
      sessions: sessions,
    );

    final streak = goals.tracksStreak
        ? const StreakCalculator().calculate(
            today: today,
            dailyTarget: goals.dailyTargetForStreak!,
            sessions: sessions,
            vacations: vacations,
            previousLongestStreak: previousLongest,
          )
        : const StreakResult.disabled();

    domain.VacationPeriod? activeVacation;
    for (final v in vacations) {
      if (v.covers(today)) {
        activeVacation = v;
        break;
      }
    }

    final recent = sessions.take(10).toList();
    final goalProgress = calculator.snapshot(
      date: today,
      goals: goals,
      sessions: sessions,
    ).progress;

    return DashboardData(
      today: today,
      goals: goals,
      todayTotal: todayTotal,
      weekTotal: weekTotal,
      monthTotal: monthTotal,
      streak: streak,
      activeVacation: activeVacation,
      recentSessions: recent,
      goalProgress: goalProgress,
    );
  }

  Future<List<WorkoutSessionRecord>> _allCompletedSessions() async {
    final query =
        _db.select(_db.workoutSessions).join([
            leftOuterJoin(
              _db.sessionHeartRates,
              _db.sessionHeartRates.sessionId.equalsExp(_db.workoutSessions.id),
            ),
          ])
          ..where(
            _db.workoutSessions.status.equalsValue(
              WorkoutSessionStatus.completed,
            ),
          )
          ..orderBy([OrderingTerm.desc(_db.workoutSessions.endedAt)]);
    final rows = await query.get();
    return rows
        .map(
          (r) => _mapSession(
            r.readTable(_db.workoutSessions),
            r.readTableOrNull(_db.sessionHeartRates),
          ),
        )
        .toList();
  }

  Future<List<domain.VacationPeriod>> _allVacations() async {
    final rows = await (_db.select(
      _db.vacationPeriods,
    )..orderBy([(t) => OrderingTerm.asc(t.startDate)])).get();
    return rows
        .map(
          (r) => domain.VacationPeriod(
            startDate: LocalDate.fromDateTime(r.startDate),
            endDate: r.endDate == null
                ? null
                : LocalDate.fromDateTime(r.endDate!),
            mode: r.mode,
          ),
        )
        .toList();
  }

  /// Saves a completed session and updates daily totals + streak in one transaction.
  Future<SavedWorkoutSession> saveCompletedSession({
    required DateTime startedAt,
    required DateTime endedAt,
    required int repCount,
  }) async {
    if (repCount < 0) {
      throw ArgumentError.value(repCount, 'repCount', 'Must not be negative.');
    }
    final id = _uuid.v4();
    final durationSeconds = endedAt
        .difference(startedAt)
        .inSeconds
        .clamp(0, 86400);
    await _db.transaction(() async {
      await _db
          .into(_db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: id,
              startedAt: startedAt,
              endedAt: endedAt,
              repCount: repCount,
              durationSeconds: durationSeconds,
              status: WorkoutSessionStatus.completed,
            ),
          );
      await _recomputeDailyTotal(LocalDate.fromDateTime(endedAt));
      await _recomputeStreak();
    });
    return SavedWorkoutSession(
      id: id,
      startedAt: startedAt,
      endedAt: endedAt,
      repCount: repCount,
    );
  }

  Future<void> _recomputeDailyTotal(LocalDate day) async {
    final start = day.toDateTime();
    final end = day.addDays(1).toDateTime();
    final rows =
        await (_db.select(_db.workoutSessions)..where(
              (t) =>
                  t.status.equalsValue(WorkoutSessionStatus.completed) &
                  t.endedAt.isBiggerOrEqualValue(start) &
                  t.endedAt.isSmallerThanValue(end),
            ))
            .get();
    final total = rows.fold<int>(0, (sum, r) => sum + r.repCount);
    final goals = await getGoals();
    final goalMet = goals.period == GoalPeriod.daily && goals.target != null
        ? total >= goals.target!
        : false;
    await _db
        .into(_db.dailyTotals)
        .insertOnConflictUpdate(
          DailyTotalsCompanion(
            date: Value(start),
            totalReps: Value(total),
            goalMet: Value(goalMet),
          ),
        );
  }

  Future<void> _recomputeStreak() async {
    final today = LocalDate.fromDateTime(DateTime.now());
    final goals = await getGoals();

    if (!goals.tracksStreak) {
      await _db
          .into(_db.streakStates)
          .insertOnConflictUpdate(
            const StreakStatesCompanion(
              id: Value(_singletonId),
              currentStreak: Value(0),
              longestStreak: Value(0),
              lastCountedDate: Value(null),
            ),
          );
      return;
    }

    final sessions = await _allCompletedSessions();
    final vacations = await _allVacations();
    final existing = await (_db.select(
      _db.streakStates,
    )..where((t) => t.id.equals(_singletonId))).getSingleOrNull();
    final previousLongest = existing?.longestStreak ?? 0;

    final result = const StreakCalculator().calculate(
      today: today,
      dailyTarget: goals.dailyTargetForStreak!,
      sessions: sessions,
      vacations: vacations,
      previousLongestStreak: previousLongest,
    );

    await _db
        .into(_db.streakStates)
        .insertOnConflictUpdate(
          StreakStatesCompanion(
            id: const Value(_singletonId),
            currentStreak: Value(result.currentStreak),
            longestStreak: Value(result.longestStreak),
            lastCountedDate: Value(result.lastSuccessfulDate?.toDateTime()),
          ),
        );
  }
}
