import 'date_range.dart';
import 'goal_targets.dart';
import 'local_date.dart';

/// Progress toward one goal over an inclusive date range.
class GoalProgress {
  const GoalProgress({
    required this.range,
    required this.target,
    required this.achieved,
  });

  final DateRange range;
  final int target;
  final int achieved;

  int get remaining {
    final value = target - achieved;
    return value > 0 ? value : 0;
  }

  bool get isMet => achieved >= target;

  /// A clamped 0..1 fraction suitable for progress bars.
  double get fraction {
    if (achieved >= target) return 1;
    return achieved / target;
  }

  @override
  String toString() {
    return 'GoalProgress($range, $achieved/$target)';
  }
}

/// Daily, weekly and monthly progress computed for a single reference date.
class ProgressSnapshot {
  const ProgressSnapshot({
    required this.date,
    required this.goals,
    required this.daily,
    required this.weekly,
    required this.monthly,
  });

  final LocalDate date;
  final GoalTargets goals;
  final GoalProgress daily;
  final GoalProgress weekly;
  final GoalProgress monthly;
}
