import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_provider_kind.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/presentation/health_settings_section.dart';

Future<void> _pumpSection(
  WidgetTester tester,
  FakeHealthService service,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [healthServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: HealthSettingsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows connected state for granted read access', (tester) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      ),
    );

    expect(find.text('HEALTH'), findsOneWidget);
    expect(find.text('Apple Health'), findsOneWidget);
    expect(find.text('Read heart rate from Apple Health'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
  });

  testWidgets('shows setup required when Health Connect needs install', (
    tester,
  ) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.healthConnect,
        availability: HealthAvailability.needsInstall,
        readAccess: HealthReadAccess.denied,
      ),
    );

    expect(find.text('Health Connect'), findsOneWidget);
    expect(find.text('Setup required'), findsOneWidget);
  });

  testWidgets('hides the section on unsupported platforms', (tester) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.unsupported,
        availability: HealthAvailability.unsupportedDevice,
        readAccess: HealthReadAccess.notRequested,
      ),
    );

    expect(find.text('HEALTH'), findsNothing);
    expect(find.byType(HealthSettingsSection), findsOneWidget);
  });
}
