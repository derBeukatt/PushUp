import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_provider_kind.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/presentation/health_settings_section.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

Future<void> _pumpSection(
  WidgetTester tester,
  FakeHealthService service, {
  bool enabled = true,
  bool readHeartRate = true,
  bool writeWorkouts = false,
}) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(database.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        healthServiceProvider.overrideWithValue(service),
        databaseProvider.overrideWithValue(database),
        healthEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(enabled),
        ),
        healthReadHeartRateProvider.overrideWith(
          () => SavedValueNotifier<bool>(readHeartRate),
        ),
        healthWriteWorkoutsProvider.overrideWith(
          () => SavedValueNotifier<bool>(writeWorkouts),
        ),
      ],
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
    expect(find.text('Manage'), findsOneWidget);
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

  testWidgets('shows Off and Set up when not enabled', (tester) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        readAccess: HealthReadAccess.notRequested,
      ),
      enabled: false,
    );

    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Set up'), findsOneWidget);
    expect(
      find.text('Turn on to add heart rate to your workouts'),
      findsOneWidget,
    );
  });

  testWidgets('shows permission needed when denied', (tester) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.healthConnect,
        readAccess: HealthReadAccess.denied,
      ),
    );

    expect(find.text('Permission needed'), findsOneWidget);
  });

  testWidgets('shows partial access when workout saving is not granted', (
    tester,
  ) async {
    await _pumpSection(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.healthConnect,
        readAccess: HealthReadAccess.granted,
        workoutWriteAccess: false,
      ),
      writeWorkouts: true,
    );

    expect(find.text('Partial access'), findsOneWidget);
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
