import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/domain/models/enums.dart';

void main() {
  test('schema is created and a workout session can be persisted', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await database
        .into(database.workoutSessions)
        .insert(
          WorkoutSessionsCompanion.insert(
            id: 'session-1',
            startedAt: DateTime(2026, 12, 14, 8),
            endedAt: DateTime(2026, 12, 14, 8, 3),
            repCount: 20,
            durationSeconds: 180,
            status: WorkoutSessionStatus.completed,
          ),
        );

    final sessions = await database.select(database.workoutSessions).get();

    expect(sessions, hasLength(1));
    expect(sessions.single.repCount, 20);
    expect(sessions.single.status, WorkoutSessionStatus.completed);
  });

  test('vacation modes are stored as readable enum names', () async {
    final database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);

    await database
        .into(database.vacationPeriods)
        .insert(
          VacationPeriodsCompanion.insert(
            id: 'vacation-1',
            startDate: DateTime(2026, 12, 20),
            endDate: Value(DateTime(2026, 12, 27)),
            mode: VacationMode.vacation,
            createdAt: DateTime(2026, 12, 14),
          ),
        );

    final periods = await database.select(database.vacationPeriods).get();

    expect(periods.single.mode, VacationMode.vacation);
    expect(periods.single.endDate, DateTime(2026, 12, 27));
  });
}
