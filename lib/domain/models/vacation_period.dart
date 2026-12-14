import 'enums.dart';
import 'local_date.dart';

/// A date range in which daily streak evaluation is paused.
///
/// The range is inclusive on both ends. A `null` [endDate] means the period is
/// open-ended until the user turns the mode off.
class VacationPeriod {
  VacationPeriod({required this.startDate, this.endDate, required this.mode}) {
    final end = endDate;
    if (end != null && end.isBefore(startDate)) {
      throw ArgumentError.value(
        this,
        'endDate',
        'End date must be on or after the start date.',
      );
    }
  }

  final LocalDate startDate;
  final LocalDate? endDate;
  final VacationMode mode;

  bool get isOpenEnded => endDate == null;

  bool covers(LocalDate date) {
    final end = endDate;
    return date.isOnOrAfter(startDate) &&
        (end == null || date.isOnOrBefore(end));
  }

  bool overlaps(VacationPeriod other) {
    final thisEnd = endDate;
    final otherEnd = other.endDate;

    final startsBeforeOtherEnds =
        otherEnd == null || startDate.isOnOrBefore(otherEnd);
    final otherStartsBeforeThisEnds =
        thisEnd == null || other.startDate.isOnOrBefore(thisEnd);

    return startsBeforeOtherEnds && otherStartsBeforeThisEnds;
  }

  /// True when the two ranges have no gap between them, for example
  /// Dec 20–22 and Dec 23–25.
  bool isAdjacentTo(VacationPeriod other) {
    final thisEnd = endDate;
    final otherEnd = other.endDate;
    return (thisEnd != null && thisEnd.addDays(1) == other.startDate) ||
        (otherEnd != null && otherEnd.addDays(1) == startDate);
  }

  /// Merges two ranges. Both periods must use the same mode.
  VacationPeriod mergeWith(VacationPeriod other) {
    if (mode != other.mode) {
      throw ArgumentError(
        'Cannot merge vacation periods with different modes.',
      );
    }

    final mergedStart = startDate.isBefore(other.startDate)
        ? startDate
        : other.startDate;

    final thisEnd = endDate;
    final otherEnd = other.endDate;
    final LocalDate? mergedEnd;
    if (thisEnd == null || otherEnd == null) {
      mergedEnd = null;
    } else {
      mergedEnd = thisEnd.isAfter(otherEnd) ? thisEnd : otherEnd;
    }

    return VacationPeriod(
      startDate: mergedStart,
      endDate: mergedEnd,
      mode: mode,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is VacationPeriod &&
        startDate == other.startDate &&
        endDate == other.endDate &&
        mode == other.mode;
  }

  @override
  int get hashCode => Object.hash(startDate, endDate, mode);

  @override
  String toString() {
    return 'VacationPeriod($startDate..${endDate ?? 'open'}, ${mode.name})';
  }
}
