/// The kind of goal the user is currently tracking.
enum GoalPeriod { daily, weekly, monthly }

extension GoalPeriodX on GoalPeriod {
  String get label => switch (this) {
        GoalPeriod.daily => 'Daily',
        GoalPeriod.weekly => 'Weekly',
        GoalPeriod.monthly => 'Monthly',
      };

  String get settingsTitle => switch (this) {
        GoalPeriod.daily => 'Daily goal',
        GoalPeriod.weekly => 'Weekly goal',
        GoalPeriod.monthly => 'Monthly goal',
      };

  String get settingsSubtitle => switch (this) {
        GoalPeriod.daily => 'Push-ups to hit every day',
        GoalPeriod.weekly => 'Push-ups across the week',
        GoalPeriod.monthly => 'Push-ups across the month',
      };
}

/// The user's single active push-up goal.
///
/// [period] and [target] are both null when no goal is configured.
class GoalTargets {
  const GoalTargets({this.period, this.target});

  const GoalTargets.none() : period = null, target = null;

  final GoalPeriod? period;
  final int? target;

  bool get isSet => period != null && target != null && target! > 0;

  int get dailyTargetForStreak {
    if (period == GoalPeriod.daily && target != null && target! > 0) {
      return target!;
    }
    return 1;
  }

  GoalTargets copyWith({GoalPeriod? period, int? target, bool clear = false}) {
    if (clear) return const GoalTargets.none();
    return GoalTargets(
      period: period ?? this.period,
      target: target ?? this.target,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GoalTargets && period == other.period && target == other.target;
  }

  @override
  int get hashCode => Object.hash(period, target);

  @override
  String toString() => 'GoalTargets(period: $period, target: $target)';
}
