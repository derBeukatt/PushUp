import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';

void main() {
  group('WorkoutRepository', () {
    late AppDatabase db;
    late WorkoutRepository repo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = WorkoutRepository(db);
      await repo.ensureDefaults();
    });

    tearDown(() async {
      await db.close();
    });

    test('starts with no goal configured by default', () async {
      final goals = await repo.getGoals();
      expect(goals, defaultGoalTargets);
      expect(goals.isSet, isFalse);

      final streakRow = await db.select(db.streakStates).getSingle();
      expect(streakRow.currentStreak, 0);
      expect(streakRow.longestStreak, 0);
    });

    test(
      'saveCompletedSession persists session and updates daily total',
      () async {
        final endedAt = DateTime.now();
        final startedAt = endedAt.subtract(const Duration(minutes: 2));

        final saved = await repo.saveCompletedSession(
          startedAt: startedAt,
          endedAt: endedAt,
          repCount: 20,
        );

        expect(saved.repCount, 20);
        expect(saved.startedAt, startedAt);
        expect(saved.endedAt, endedAt);
        expect(saved.id, isNotEmpty);

        final sessions = await db.select(db.workoutSessions).get();
        expect(sessions, hasLength(1));
        expect(sessions.single.id, saved.id);
        expect(sessions.single.repCount, 20);
        expect(sessions.single.durationSeconds, 120);

        final totals = await db.select(db.dailyTotals).get();
        expect(totals, hasLength(1));
        expect(totals.single.totalReps, 20);
        expect(totals.single.goalMet, isFalse);
      },
    );

    test('meeting the daily goal updates streak state', () async {
      final endedAt = DateTime.now();
      final startedAt = endedAt.subtract(const Duration(minutes: 3));

      await repo.saveGoals(const GoalTargets(period: GoalPeriod.daily, target: 10));
      await repo.saveCompletedSession(
        startedAt: startedAt,
        endedAt: endedAt,
        repCount: 12,
      );

      final streakRow = await db.select(db.streakStates).getSingle();
      expect(streakRow.currentStreak, 1);
      expect(streakRow.longestStreak, 1);

      final totals = await db.select(db.dailyTotals).get();
      expect(totals.single.goalMet, isTrue);
    });

    test('discarded/zero-rep sessions are not saved', () async {
      final endedAt = DateTime.now();
      final startedAt = endedAt.subtract(const Duration(minutes: 1));

      await expectLater(
        () => repo.saveCompletedSession(
          startedAt: startedAt,
          endedAt: endedAt,
          repCount: -1,
        ),
        throwsArgumentError,
      );

      final sessions = await db.select(db.workoutSessions).get();
      expect(sessions, isEmpty);
    });
  });
}
