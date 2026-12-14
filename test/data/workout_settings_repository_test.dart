import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart' hide VacationPeriod;
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/vacation_period.dart';
import 'package:pushup_tracker/domain/services/vacation_calendar.dart';

void main() {
  group('WorkoutRepository settings & vacation periods', () {
    late AppDatabase db;
    late WorkoutRepository repo;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      repo = WorkoutRepository(db);
      await repo.ensureDefaults();
    });

    tearDown(() async => db.close());

    test('app settings round-trip', () async {
      await repo.saveSetting('theme_mode', 'dark');
      expect(await repo.getSetting('theme_mode'), 'dark');
      expect(await repo.getSetting('missing'), isNull);
    });

    test('adds and merges adjacent same-mode vacation periods', () async {
      await repo.addVacationPeriod(
        VacationPeriod(
          startDate: LocalDate(2026, 12, 20),
          endDate: LocalDate(2026, 12, 22),
          mode: VacationMode.vacation,
        ),
      );
      await repo.addVacationPeriod(
        VacationPeriod(
          startDate: LocalDate(2026, 12, 23),
          endDate: LocalDate(2026, 12, 25),
          mode: VacationMode.vacation,
        ),
      );

      final periods = await db.select(db.vacationPeriods).get();
      expect(periods, hasLength(1));
      expect(periods.single.startDate, DateTime(2026, 12, 20));
      expect(periods.single.endDate, DateTime(2026, 12, 25));
    });

    test('rejects overlapping different-mode periods', () async {
      await repo.addVacationPeriod(
        VacationPeriod(
          startDate: LocalDate(2026, 12, 20),
          endDate: LocalDate(2026, 12, 25),
          mode: VacationMode.vacation,
        ),
      );
      await expectLater(
        repo.addVacationPeriod(
          VacationPeriod(
            startDate: LocalDate(2026, 12, 22),
            mode: VacationMode.sickness,
          ),
        ),
        throwsA(isA<VacationPeriodConflict>()),
      );
    });

    test('ends open-ended periods and deletes by id', () async {
      await repo.addVacationPeriod(
        VacationPeriod(
          startDate: LocalDate(2026, 12, 20),
          mode: VacationMode.sickness,
        ),
      );
      await repo.endVacationPeriods(endDate: LocalDate(2026, 12, 24));
      var row = (await db.select(db.vacationPeriods).get()).single;
      expect(row.endDate, DateTime(2026, 12, 24));

      await repo.deleteVacationPeriod(row.id);
      expect(await db.select(db.vacationPeriods).get(), isEmpty);
    });
  });
}
