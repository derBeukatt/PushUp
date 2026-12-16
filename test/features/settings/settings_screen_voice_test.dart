import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/app/theme/theme_mode_provider.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/goal_targets.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_screen.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/domain/voice_language.dart';
import 'package:pushup_tracker/features/workout/domain/workout_rest_behavior.dart';

void main() {
  late AppDatabase database;

  Future<void> pumpSettings(
    WidgetTester tester, {
    RepCountingMode mode = RepCountingMode.voice,
    VoiceLanguage language = VoiceLanguage.german,
    bool preferOnDevice = false,
    bool introSeen = true,
  }) async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeModeProvider.overrideWith(ThemeModeNotifier.new),
          goalsProvider.overrideWith(
            (ref) => Stream.value(const GoalTargets.none()),
          ),
          vacationPeriodsProvider.overrideWith((ref) => Stream.value(const [])),
          savedSensitivityProvider.overrideWith(
            () => SavedValueNotifier<RepSensitivity>(RepSensitivity.strict),
          ),
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(mode),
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
          savedVoiceLanguageProvider.overrideWith(
            () => SavedValueNotifier<VoiceLanguage>(language),
          ),
          voicePreferOnDeviceProvider.overrideWith(
            () => SavedValueNotifier<bool>(preferOnDevice),
          ),
          voiceIntroSeenProvider.overrideWith(
            () => SavedValueNotifier<bool>(introSeen),
          ),
          databaseProvider.overrideWithValue(database),
        ],
        child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('voice mode shows language and on-device controls', (
    tester,
  ) async {
    await pumpSettings(tester);

    expect(find.text('Voice', skipOffstage: false), findsOneWidget);
    expect(find.text('Voice language', skipOffstage: false), findsOneWidget);
    expect(find.text('Deutsch', skipOffstage: false), findsNWidgets(2));
    expect(
      find.text('Prefer on-device recognition', skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Audio is never recorded or stored',
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    final onDeviceSwitch = tester.widget<SwitchListTile>(
      find.widgetWithText(
        SwitchListTile,
        'Prefer on-device recognition',
        skipOffstage: false,
      ),
    );
    expect(onDeviceSwitch.value, isFalse);
  });

  testWidgets('on-device switch persists immediately', (tester) async {
    await pumpSettings(tester);

    final finder = find.widgetWithText(
      SwitchListTile,
      'Prefer on-device recognition',
      skipOffstage: false,
    );
    expect(tester.widget<SwitchListTile>(finder).value, isFalse);

    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(finder).value, isTrue);
  });

  testWidgets('mode dialog offers camera, voice and manual', (tester) async {
    await pumpSettings(tester, mode: RepCountingMode.manual);

    await tester.tap(find.text('Rep counting mode'));
    await tester.pumpAndSettle();

    expect(find.text('Camera'), findsOneWidget);
    expect(
      find.text('Camera counts reps, with manual correction'),
      findsOneWidget,
    );
    expect(find.text('Count reps out loud — microphone only'), findsOneWidget);
    expect(
      find.text('Manual only — camera and detection are disabled'),
      findsNWidgets(2),
    );
  });

  testWidgets('selecting voice the first time shows the privacy intro', (
    tester,
  ) async {
    await pumpSettings(
      tester,
      mode: RepCountingMode.manual,
      introSeen: false,
    );

    await tester.tap(find.text('Rep counting mode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Count reps out loud — microphone only'));
    await tester.pumpAndSettle();

    expect(find.text('Voice counting'), findsOneWidget);
    expect(find.textContaining('never records or stores audio'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Voice language', skipOffstage: false), findsOneWidget);
  });

  testWidgets('language dialog lists supported languages', (tester) async {
    await pumpSettings(tester);

    await tester.ensureVisible(find.text('Voice language', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voice language'));
    await tester.pumpAndSettle();

    expect(find.text('Automatic (device language)'), findsOneWidget);
    expect(find.text('Portuguese'), findsOneWidget);
    expect(find.text('Dutch'), findsOneWidget);
    expect(
      find.textContaining('Other languages work when the recognizer returns'),
      findsOneWidget,
    );
  });
}
