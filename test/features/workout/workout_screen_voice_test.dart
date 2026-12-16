import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/data/speech_recognition_service.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/voice_language.dart';
import 'package:pushup_tracker/features/workout/domain/voice_session_state.dart';
import 'package:pushup_tracker/features/workout/presentation/voice_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

void main() {
  Future<FakeSpeechRecognitionService> pumpVoiceWorkout(
    WidgetTester tester, {
    VoiceRecognitionAvailability availability =
        VoiceRecognitionAvailability.available,
  }) async {
    final speech = FakeSpeechRecognitionService(
      availability: availability,
      availableLocales: const [
        VoiceLocale(localeId: 'en_US', name: 'English (United States)'),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.voice),
          ),
          savedVoiceLanguageProvider.overrideWith(
            () => SavedValueNotifier<VoiceLanguage>(VoiceLanguage.english),
          ),
          voicePreferOnDeviceProvider.overrideWith(
            () => SavedValueNotifier<bool>(true),
          ),
          speechRecognitionServiceProvider.overrideWithValue(speech),
        ],
        child: const MaterialApp(home: WorkoutScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return speech;
  }

  testWidgets('voice stage shows listening state without camera UI', (
    tester,
  ) async {
    final speech = await pumpVoiceWorkout(tester);

    expect(find.text('LISTENING'), findsOneWidget);
    expect(
      find.textContaining('Count your reps out loud'),
      findsOneWidget,
    );
    expect(find.text('English (United States)'), findsOneWidget);
    expect(find.text('Initializing camera…'), findsNothing);
    expect(find.byTooltip('Recalibrate'), findsNothing);
    expect(speech.startCalls, 1);
  });

  testWidgets('+1 / -1 work and transcripts update the count', (tester) async {
    final speech = await pumpVoiceWorkout(tester);

    await tester.tap(find.text('+1 rep'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1'), findsOneWidget);

    await tester.tap(find.text('-1 rep'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('0'), findsOneWidget);

    speech.emitTranscript(
      const VoiceTranscript(text: 'twenty three', isFinal: true),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('23'), findsOneWidget);
    expect(find.textContaining('twenty three'), findsOneWidget);
  });

  testWidgets('permission denial shows the manual fallback', (tester) async {
    await pumpVoiceWorkout(
      tester,
      availability: VoiceRecognitionAvailability.permissionDenied,
    );

    expect(find.text('MIC OFF'), findsOneWidget);
    expect(
      find.textContaining('Microphone permission denied'),
      findsWidgets,
    );

    await tester.tap(find.text('+1 rep'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('rest pauses the microphone and cancel resumes it', (
    tester,
  ) async {
    final speech = await pumpVoiceWorkout(tester);
    expect(speech.startCalls, 1);

    await tester.tap(find.text('Rest 1:00'));
    await tester.pump();
    expect(find.text('RESTING'), findsOneWidget);
    expect(speech.cancelCalls, 1);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(find.text('LISTENING'), findsOneWidget);
    expect(speech.startCalls, 2);
  });
}
