import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/history/presentation/history_screen.dart';

void main() {
  testWidgets('shows empty state when there are no sessions', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentSessionsProvider.overrideWith((ref) => Stream.value(const [])),
          dailyTotals7Provider.overrideWith(
            (ref) => Stream.value([
              for (var i = 6; i >= 0; i--)
                DailyTotalPoint(
                  date: LocalDate(2026, 12, 14).addDays(-i),
                  total: 0,
                ),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.textContaining('No workouts yet'), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
  });

  testWidgets('renders recent sessions list', (tester) async {
    final sessions = [
      WorkoutSessionRecord(
        id: 's1',
        completedAt: DateTime(2026, 12, 14, 9, 30),
        repCount: 25,
      ),
      WorkoutSessionRecord(
        id: 's2',
        completedAt: DateTime(2026, 12, 13, 18, 0),
        repCount: 10,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentSessionsProvider.overrideWith((ref) => Stream.value(sessions)),
          dailyTotals7Provider.overrideWith(
            (ref) => Stream.value([
              for (var i = 6; i >= 0; i--)
                DailyTotalPoint(
                  date: LocalDate(2026, 12, 14).addDays(-i),
                  total: i == 0 ? 25 : 0,
                ),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('25 reps'), findsOneWidget);
    expect(find.text('10 reps'), findsOneWidget);
    expect(find.textContaining('No workouts yet'), findsNothing);
  });
}
