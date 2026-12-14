/// The user's three active push-up targets.
class GoalTargets {
  GoalTargets({
    required this.daily,
    required this.weekly,
    required this.monthly,
  }) {
    _validate('daily', daily);
    _validate('weekly', weekly);
    _validate('monthly', monthly);
  }

  final int daily;
  final int weekly;
  final int monthly;

  static void _validate(String name, int value) {
    if (value < 1) {
      throw ArgumentError.value(value, name, 'Goal targets must be positive.');
    }
  }

  GoalTargets copyWith({int? daily, int? weekly, int? monthly}) {
    return GoalTargets(
      daily: daily ?? this.daily,
      weekly: weekly ?? this.weekly,
      monthly: monthly ?? this.monthly,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GoalTargets &&
        daily == other.daily &&
        weekly == other.weekly &&
        monthly == other.monthly;
  }

  @override
  int get hashCode => Object.hash(daily, weekly, monthly);

  @override
  String toString() {
    return 'GoalTargets(daily: $daily, weekly: $weekly, monthly: $monthly)';
  }
}
