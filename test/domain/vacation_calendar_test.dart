import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/domain/models/enums.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/vacation_period.dart';
import 'package:pushup_tracker/domain/services/vacation_calendar.dart';

void main() {
  group('VacationPeriod', () {
    test('covers start and end dates inclusively', () {
      final period = VacationPeriod(
        startDate: const LocalDate(2026, 12, 20),
        endDate: const LocalDate(2026, 12, 27),
        mode: VacationMode.vacation,
      );

      expect(period.covers(const LocalDate(2026, 12, 19)), isFalse);
      expect(period.covers(const LocalDate(2026, 12, 20)), isTrue);
      expect(period.covers(const LocalDate(2026, 12, 27)), isTrue);
      expect(period.covers(const LocalDate(2026, 12, 28)), isFalse);
    });

    test('an open-ended period covers every future date', () {
      final period = VacationPeriod(
        startDate: const LocalDate(2026, 12, 20),
        mode: VacationMode.sickness,
      );

      expect(period.isOpenEnded, isTrue);
      expect(period.covers(const LocalDate(2026, 12, 20)), isTrue);
      expect(period.covers(const LocalDate(2030, 1, 1)), isTrue);
    });

    test('rejects an end date before the start date', () {
      expect(
        () => VacationPeriod(
          startDate: const LocalDate(2026, 12, 20),
          endDate: const LocalDate(2026, 12, 19),
          mode: VacationMode.vacation,
        ),
        throwsArgumentError,
      );
    });

    test('detects overlaps against open-ended ranges', () {
      final open = VacationPeriod(
        startDate: const LocalDate(2026, 12, 20),
        mode: VacationMode.vacation,
      );
      final later = VacationPeriod(
        startDate: const LocalDate(2027, 1, 1),
        endDate: const LocalDate(2027, 1, 5),
        mode: VacationMode.vacation,
      );

      expect(open.overlaps(later), isTrue);
      expect(later.overlaps(open), isTrue);
    });
  });

  group('VacationCalendar', () {
    test('merges overlapping ranges of the same mode', () {
      final calendar = VacationCalendar([
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 20),
          endDate: const LocalDate(2026, 12, 23),
          mode: VacationMode.vacation,
        ),
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 22),
          endDate: const LocalDate(2026, 12, 27),
          mode: VacationMode.vacation,
        ),
      ]);

      expect(calendar.periods, hasLength(1));
      expect(calendar.periods.single.startDate, const LocalDate(2026, 12, 20));
      expect(calendar.periods.single.endDate, const LocalDate(2026, 12, 27));
    });

    test('merges adjacent ranges of the same mode', () {
      final calendar = VacationCalendar([
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 20),
          endDate: const LocalDate(2026, 12, 22),
          mode: VacationMode.sickness,
        ),
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 23),
          endDate: const LocalDate(2026, 12, 25),
          mode: VacationMode.sickness,
        ),
      ]);

      expect(calendar.periods, hasLength(1));
      expect(calendar.periods.single.endDate, const LocalDate(2026, 12, 25));
      expect(calendar.isExempt(const LocalDate(2026, 12, 22)), isTrue);
      expect(calendar.isExempt(const LocalDate(2026, 12, 23)), isTrue);
    });

    test('an open-ended period absorbs a later same-mode range', () {
      final calendar = VacationCalendar([
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 20),
          mode: VacationMode.vacation,
        ),
        VacationPeriod(
          startDate: const LocalDate(2027, 1, 1),
          endDate: const LocalDate(2027, 1, 5),
          mode: VacationMode.vacation,
        ),
      ]);

      expect(calendar.periods, hasLength(1));
      expect(calendar.periods.single.isOpenEnded, isTrue);
    });

    test('rejects overlapping ranges with different modes', () {
      expect(
        () => VacationCalendar([
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 20),
            endDate: const LocalDate(2026, 12, 27),
            mode: VacationMode.vacation,
          ),
          VacationPeriod(
            startDate: const LocalDate(2026, 12, 26),
            endDate: const LocalDate(2026, 12, 29),
            mode: VacationMode.sickness,
          ),
        ]),
        throwsA(isA<VacationPeriodConflict>()),
      );
    });

    test('allows adjacent ranges with different modes', () {
      final calendar = VacationCalendar([
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 20),
          endDate: const LocalDate(2026, 12, 22),
          mode: VacationMode.vacation,
        ),
        VacationPeriod(
          startDate: const LocalDate(2026, 12, 23),
          endDate: const LocalDate(2026, 12, 25),
          mode: VacationMode.sickness,
        ),
      ]);

      expect(calendar.periods, hasLength(2));
      expect(
        calendar.modeOn(const LocalDate(2026, 12, 21)),
        VacationMode.vacation,
      );
      expect(
        calendar.modeOn(const LocalDate(2026, 12, 24)),
        VacationMode.sickness,
      );
      expect(calendar.modeOn(const LocalDate(2026, 12, 26)), isNull);
    });

    test('is empty when no periods exist', () {
      final calendar = VacationCalendar(const []);

      expect(calendar.isEmpty, isTrue);
      expect(calendar.isExempt(const LocalDate(2026, 12, 14)), isFalse);
    });
  });
}
