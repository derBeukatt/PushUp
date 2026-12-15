import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

void main() {
  testWidgets('manual mode shows only the manual counting flow', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
          ),
        ],
        child: const MaterialApp(home: WorkoutScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MANUAL'), findsOneWidget);
    expect(
      find.text('Manual counting — tap +1 rep after each push-up'),
      findsOneWidget,
    );
    expect(find.text('Initializing camera…'), findsNothing);
    expect(find.text('Recalibrate'), findsNothing);

    await tester.tap(find.text('+1 rep'));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('manual rest timer can be cancelled while running', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedRepCountingModeProvider.overrideWith(
            () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
          ),
        ],
        child: const MaterialApp(home: WorkoutScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rest 1:00'));
    await tester.pump();
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Session paused'), findsNothing);
    expect(
      find.text('Manual counting — tap +1 rep after each push-up'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel'), findsNothing);
    expect(
      find.text('Manual counting — tap +1 rep after each push-up'),
      findsOneWidget,
    );
  });
}
