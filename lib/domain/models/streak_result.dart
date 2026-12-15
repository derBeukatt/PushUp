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
    this.trackingEnabled = true,
  });

  const StreakResult.disabled()
      : currentStreak = 0,
        longestStreak = 0,
        todayExempt = false,
        todayMode = null,
        dailyGoalMetToday = false,
        lastSuccessfulDate = null,
        trackingEnabled = false;

  final int currentStreak;
  final int longestStreak;
  final bool todayExempt;
  final VacationMode? todayMode;
  final bool dailyGoalMetToday;
  final LocalDate? lastSuccessfulDate;

  /// False when no daily goal is configured, so streaks are not tracked.
  final bool trackingEnabled;

  @override
  String toString() {
    return 'StreakResult(current: $currentStreak, longest: $longestStreak, '
        'todayExempt: $todayExempt, goalMetToday: $dailyGoalMetToday, '
        'trackingEnabled: $trackingEnabled)';
  }
}
