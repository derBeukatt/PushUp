import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/app/theme/theme_mode_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/domain/workout_rest_behavior.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_screen.dart';

void main() {
  testWidgets('shows persisted settings values', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeModeProvider.overrideWith(ThemeModeNotifier.new),
          goalsProvider.overrideWith(
            (ref) => Stream.value(
              const GoalTargets(period: GoalPeriod.daily, target: 42),
            ),
          ),
          vacationPeriodsProvider.overrideWith((ref) => Stream.value(const [])),
          savedSensitivityProvider.overrideWith(
            () => SavedValueNotifier<RepSensitivity>(RepSensitivity.strict),
          ),
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
          ),
          savedRestSecondsProvider.overrideWith(
            () => SavedValueNotifier<int>(75),
          ),
          savedWorkoutRestBehaviorProvider.overrideWith(
            () => SavedValueNotifier<WorkoutRestBehavior>(
              WorkoutRestBehavior.pause,
            ),
          ),
          hapticsEnabledProvider.overrideWith(
            () => SavedValueNotifier<bool>(false),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Daily goal'), findsOneWidget);
    expect(find.text('42 push-ups per day'), findsOneWidget);
    expect(find.text('01:15', skipOffstage: false), findsOneWidget);
    expect(find.text('strict', skipOffstage: false), findsOneWidget);
    expect(find.text('Rep counting mode', skipOffstage: false), findsOneWidget);
    expect(find.text('Manual', skipOffstage: false), findsOneWidget);
    expect(
      find.text(
        'Manual only — camera and detection are disabled',
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      find.text('Vacation & sickness mode', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Haptics on timer finish', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Workout time during rest', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.text('Pause — workout time pauses during rest', skipOffstage: false),
      findsOneWidget,
    );
  });

  test('parses workout rest behavior with default fallback', () {
    expect(parseWorkoutRestBehavior('pause'), WorkoutRestBehavior.pause);
    expect(
      parseWorkoutRestBehavior('keepRunning'),
      WorkoutRestBehavior.keepRunning,
    );
    expect(
      parseWorkoutRestBehavior('unknown'),
      WorkoutRestBehavior.keepRunning,
    );
  });
}
