/// A calendar date without a time or timezone.
///
/// Product rules (daily goals, ISO weeks, streaks and vacation exemptions) are
/// defined in local calendar terms. Using a date-only value keeps those rules
/// deterministic across DST changes and daylight-saving offsets.
class LocalDate implements Comparable<LocalDate> {
  const LocalDate(this.year, this.month, this.day);

  factory LocalDate.fromDateTime(DateTime dateTime) {
    return LocalDate(dateTime.year, dateTime.month, dateTime.day);
  }

  factory LocalDate.parse(String value) {
    final parts = value.split('-');
    if (parts.length != 3) {
      throw FormatException('Expected an ISO date (yyyy-MM-dd)', value);
    }
    return LocalDate(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  final int year;
  final int month;
  final int day;

  DateTime toDateTime() => DateTime(year, month, day);

  LocalDate addDays(int days) {
    return LocalDate.fromDateTime(DateTime(year, month, day + days));
  }

  int differenceInDays(LocalDate other) {
    final utc = DateTime.utc(year, month, day);
    final otherUtc = DateTime.utc(other.year, other.month, other.day);
    return utc.difference(otherUtc).inDays;
  }

  int get weekday => DateTime(year, month, day).weekday;

  /// Monday of the ISO-8601 week containing this date.
  LocalDate get isoWeekStart => addDays(1 - weekday);

  /// Sunday of the ISO-8601 week containing this date.
  LocalDate get isoWeekEnd => isoWeekStart.addDays(6);

  LocalDate get monthStart => LocalDate(year, month, 1);

  LocalDate get monthEnd {
    return LocalDate.fromDateTime(DateTime(year, month + 1, 0));
  }

  bool isBefore(LocalDate other) => compareTo(other) < 0;

  bool isAfter(LocalDate other) => compareTo(other) > 0;

  bool isOnOrBefore(LocalDate other) => compareTo(other) <= 0;

  bool isOnOrAfter(LocalDate other) => compareTo(other) >= 0;

  String get isoDate {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  int compareTo(LocalDate other) {
    if (year != other.year) return year.compareTo(other.year);
    if (month != other.month) return month.compareTo(other.month);
    return day.compareTo(other.day);
  }

  @override
  bool operator ==(Object other) {
    return other is LocalDate &&
        year == other.year &&
        month == other.month &&
        day == other.day;
  }

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => isoDate;
}
