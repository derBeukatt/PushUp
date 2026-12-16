import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/app/app.dart';
import 'package:pushup_tracker/app/bootstrap.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/streak_result.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/data/speech_recognition_service.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/voice_language.dart';
import 'package:pushup_tracker/features/workout/domain/voice_session_state.dart';
import 'package:pushup_tracker/features/workout/presentation/voice_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_countdown_screen.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

DashboardData _dashboardData() {
  return DashboardData(
    today: LocalDate(2026, 12, 14),
    goals: const GoalTargets.none(),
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
    goalProgress: null,
  );
}

void main() {
  testWidgets('renders the dashboard shell after bootstrap', (tester) async {
    final data = _dashboardData();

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

  testWidgets('manual mode starts the workout without the countdown', (
    tester,
  ) async {
    final data = _dashboardData();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appBootstrapProvider.overrideWith((ref) async {}),
          dashboardDataProvider.overrideWith((ref) => Stream.value(data)),
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
          ),
        ],
        child: const PushUpApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start workout'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect(find.byType(WorkoutCountdownScreen), findsNothing);
    expect(find.text('MANUAL'), findsOneWidget);
  });

  testWidgets('voice mode starts the workout without the countdown', (
    tester,
  ) async {
    final data = _dashboardData();
    final speech = FakeSpeechRecognitionService(
      availableLocales: const [
        VoiceLocale(localeId: 'en_US', name: 'English (United States)'),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appBootstrapProvider.overrideWith((ref) async {}),
          dashboardDataProvider.overrideWith((ref) => Stream.value(data)),
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.voice),
          ),
          savedVoiceLanguageProvider.overrideWith(
            () => SavedValueNotifier<VoiceLanguage>(VoiceLanguage.english),
          ),
          speechRecognitionServiceProvider.overrideWithValue(speech),
        ],
        child: const PushUpApp(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start workout'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect(find.byType(WorkoutCountdownScreen), findsNothing);
    expect(find.text('LISTENING'), findsOneWidget);
  });
}
