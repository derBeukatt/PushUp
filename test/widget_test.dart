import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/app/app.dart';
import 'package:pushup_tracker/app/bootstrap.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/streak_result.dart';

void main() {
  testWidgets('renders the dashboard shell after bootstrap', (tester) async {
    final data = DashboardData(
      today: LocalDate(2026, 12, 14),
      goals: GoalTargets(daily: 50, weekly: 300, monthly: 1200),
      todayTotal: 0,
      weekTotal: 0,
      monthTotal: 0,
      streak: const StreakResult(
        currentStreak: 0,
        longestStreak: 0,
        todayExempt: false,
        todayMode: null,
        dailyGoalMetToday: false,
        lastSuccessfulDate: null,
      ),
      activeVacation: null,
      recentSessions: const [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appBootstrapProvider.overrideWith((ref) async {}),
          dashboardDataProvider.overrideWith((ref) => Stream.value(data)),
        ],
        child: const PushUpApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Let\'s get moving.'), findsOneWidget);
    expect(find.text('Start workout'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
  });
}
