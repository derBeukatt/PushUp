import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/settings/presentation/privacy_policy_screen.dart';

void main() {
  testWidgets('privacy policy explains local health data handling', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: PrivacyPolicyScreen()));

    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('PushUp Tracker privacy policy'), findsOneWidget);
    expect(find.textContaining('does not sell your data'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Optional workout export'), 300);
    expect(find.textContaining('turn it off at any time'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Permissions you control'), 300);
    expect(
      find.textContaining('exercise write access only when you enable'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('Clearing imported health data'),
      300,
    );
    expect(
      find.textContaining('Clear imported heart rate data'),
      findsOneWidget,
    );
  });
}
