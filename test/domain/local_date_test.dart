import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';

void main() {
  group('LocalDate', () {
    test('drops the time component', () {
      final date = LocalDate.fromDateTime(DateTime(2026, 12, 14, 23, 59, 59));

      expect(date, const LocalDate(2026, 12, 14));
      expect(date.toDateTime(), DateTime(2026, 12, 14));
    });

    test('adds days across month and year boundaries', () {
      expect(
        const LocalDate(2026, 12, 31).addDays(1),
        const LocalDate(2027, 1, 1),
      );
      expect(
        const LocalDate(2026, 3, 1).addDays(-1),
        const LocalDate(2026, 2, 28),
      );
      expect(
        const LocalDate(2024, 2, 28).addDays(1),
        const LocalDate(2024, 2, 29),
      );
    });

    test('computes ISO week boundaries Monday through Sunday', () {
      const monday = LocalDate(2026, 12, 14);
      const sunday = LocalDate(2026, 12, 20);

      expect(monday.weekday, DateTime.monday);
      expect(sunday.weekday, DateTime.sunday);
      expect(monday.isoWeekStart, monday);
      expect(monday.isoWeekEnd, sunday);
      expect(sunday.isoWeekStart, monday);
      expect(sunday.isoWeekEnd, sunday);
    });

    test('computes calendar month boundaries including leap years', () {
      expect(
        const LocalDate(2026, 2, 10).monthStart,
        const LocalDate(2026, 2, 1),
      );
      expect(
        const LocalDate(2026, 2, 10).monthEnd,
        const LocalDate(2026, 2, 28),
      );
      expect(
        const LocalDate(2024, 2, 10).monthEnd,
        const LocalDate(2024, 2, 29),
      );
    });

    test('differenceInDays is based on calendar days', () {
      expect(
        const LocalDate(
          2026,
          12,
          20,
        ).differenceInDays(const LocalDate(2026, 12, 14)),
        6,
      );
      expect(
        const LocalDate(
          2026,
          1,
          1,
        ).differenceInDays(const LocalDate(2025, 12, 31)),
        1,
      );
    });
  });
}
