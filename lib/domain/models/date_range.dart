import 'local_date.dart';

/// An inclusive range of local calendar dates.
class DateRange {
  DateRange({required this.start, required this.end}) {
    if (end.isBefore(start)) {
      throw ArgumentError.value(
        this,
        'range',
        'End date must be on or after the start date.',
      );
    }
  }

  final LocalDate start;
  final LocalDate end;

  bool contains(LocalDate date) {
    return date.isOnOrAfter(start) && date.isOnOrBefore(end);
  }

  int get lengthInDays => end.differenceInDays(start) + 1;

  @override
  bool operator ==(Object other) {
    return other is DateRange && start == other.start && end == other.end;
  }

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '$start..$end';
}
