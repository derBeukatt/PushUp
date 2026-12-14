import '../models/enums.dart';
import '../models/local_date.dart';
import '../models/vacation_period.dart';

/// Thrown when vacation and sickness ranges overlap with different modes.
class VacationPeriodConflict implements Exception {
  VacationPeriodConflict({required this.existing, required this.incoming});

  final VacationPeriod existing;
  final VacationPeriod incoming;

  @override
  String toString() {
    return 'VacationPeriodConflict: $existing overlaps $incoming';
  }
}

/// A normalized set of vacation/sickness ranges.
///
/// Overlapping or adjacent periods of the same mode are merged. Overlaps
/// between different modes are rejected because the user should explicitly end
/// one mode before starting the other.
class VacationCalendar {
  factory VacationCalendar(Iterable<VacationPeriod> periods) {
    final sorted = periods.toList()
      ..sort((a, b) {
        final byStart = a.startDate.compareTo(b.startDate);
        if (byStart != 0) return byStart;
        final aEnd = a.endDate;
        final bEnd = b.endDate;
        if (aEnd == null) return bEnd == null ? 0 : 1;
        if (bEnd == null) return -1;
        return aEnd.compareTo(bEnd);
      });

    final normalized = <VacationPeriod>[];
    for (final period in sorted) {
      if (normalized.isEmpty) {
        normalized.add(period);
        continue;
      }

      final previous = normalized.last;
      if (previous.overlaps(period)) {
        if (previous.mode != period.mode) {
          throw VacationPeriodConflict(existing: previous, incoming: period);
        }
        normalized[normalized.length - 1] = previous.mergeWith(period);
      } else if (previous.mode == period.mode &&
          previous.isAdjacentTo(period)) {
        normalized[normalized.length - 1] = previous.mergeWith(period);
      } else {
        normalized.add(period);
      }
    }

    return VacationCalendar._(List.unmodifiable(normalized));
  }

  const VacationCalendar._(this.periods);

  final List<VacationPeriod> periods;

  bool get isEmpty => periods.isEmpty;

  bool isExempt(LocalDate date) => periods.any((period) => period.covers(date));

  VacationMode? modeOn(LocalDate date) {
    for (final period in periods) {
      if (period.covers(date)) return period.mode;
    }
    return null;
  }
}
