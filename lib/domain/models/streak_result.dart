import 'enums.dart';
import 'local_date.dart';

/// Outcome of evaluating the user's streak against recorded workout days.
class StreakResult {
  const StreakResult({
    required this.currentStreak,
    required this.longestStreak,
    required this.todayExempt,
    required this.todayMode,
    required this.dailyGoalMetToday,
    required this.lastSuccessfulDate,
  });

  final int currentStreak;
  final int longestStreak;
  final bool todayExempt;
  final VacationMode? todayMode;
  final bool dailyGoalMetToday;
  final LocalDate? lastSuccessfulDate;

  @override
  String toString() {
    return 'StreakResult(current: $currentStreak, longest: $longestStreak, '
        'todayExempt: $todayExempt, goalMetToday: $dailyGoalMetToday)';
  }
}
