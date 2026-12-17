import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_provider_kind.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/presentation/health_setup_sheet.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

void main() {
  late AppDatabase database;

  Future<void> pumpSheet(
    WidgetTester tester,
    FakeHealthService service, {
    bool enabled = false,
    bool readHeartRate = true,
    bool writeWorkouts = false,
    int? initialStep,
  }) async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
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
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showHealthSetupSheet(context, initialStep: initialStep),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<String?> readSetting(String key) {
    return WorkoutRepository(database).getSetting(key);
  }

  testWidgets('value/privacy step explains data use and persists opt-in', (
    tester,
  ) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.healthConnect,
      readAccess: HealthReadAccess.notRequested,
    );
    await pumpSheet(tester, service);

    expect(find.text('Add heart rate to your workouts'), findsOneWidget);
    expect(find.text('Step 1 of 5'), findsOneWidget);
    expect(find.textContaining('never sells your health data'), findsOneWidget);
    expect(find.textContaining('Google Fit'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(await readSetting(PrefKeys.healthEnabled), 'true');
    expect(find.text('Health Connect is ready'), findsOneWidget);
  });

  testWidgets('Not now closes without enabling', (tester) async {
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        readAccess: HealthReadAccess.notRequested,
      ),
    );

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(find.text('Add heart rate to your workouts'), findsNothing);
    expect(await readSetting(PrefKeys.healthEnabled), isNull);
  });

  testWidgets('readiness offers install and update for Health Connect', (
    tester,
  ) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.healthConnect,
      availability: HealthAvailability.needsUpdate,
      readAccess: HealthReadAccess.denied,
    );
    await pumpSheet(tester, service, initialStep: 1);

    expect(find.text('Update Health Connect'), findsNWidgets(2));

    await tester.tap(
      find.widgetWithText(FilledButton, 'Update Health Connect'),
    );
    await tester.pumpAndSettle();
    expect(service.installCallCount, 1);

    service.availability = HealthAvailability.available;
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Health Connect is ready'), findsOneWidget);
  });

  testWidgets('unavailable device explains and closes', (tester) async {
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.healthConnect,
        availability: HealthAvailability.unsupportedDevice,
        readAccess: HealthReadAccess.denied,
      ),
      initialStep: 1,
    );

    expect(find.text('Health Connect is not available here'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Health Connect is not available here'), findsNothing);
  });

  testWidgets('iOS permission flow requests access, verifies data, and '
      'infers connected state', (tester) async {
    final service =
        FakeHealthService(
          kind: HealthProviderKind.appleHealth,
          availability: HealthAvailability.available,
          readAccess: HealthReadAccess.unknown,
          requestedAccess: HealthReadAccess.requested,
        )..setSamples([
          HeartRateSample(
            at: DateTime.now().subtract(const Duration(hours: 1)),
            bpm: 132,
            deviceModel: 'Watch',
          ),
        ]);
    await pumpSheet(tester, service, enabled: true, initialStep: 2);

    expect(find.text('Allow heart rate access'), findsOneWidget);
    expect(find.textContaining('does not tell apps'), findsOneWidget);

    await tester.tap(find.text('Allow Apple Health access'));
    await tester.pumpAndSettle();

    expect(service.requestCallCount, 1);
    expect(service.lastIncludeWorkoutWrite, isFalse);
    // Auto-advances to verification, which reads and shows success.
    expect(service.readCallCount, 1);
    expect(find.text('Connection verified'), findsOneWidget);
    expect(find.textContaining('found 1 heart-rate sample'), findsOneWidget);
    expect(find.text('Most recent source: Apple Watch'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Heart-rate preferences'), findsOneWidget);
  });

  testWidgets('denied permission shows recovery guidance and opens settings', (
    tester,
  ) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.healthConnect,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.denied,
      requestedAccess: HealthReadAccess.denied,
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 2);

    await tester.tap(find.text('Allow Health Connect access'));
    await tester.pumpAndSettle();

    expect(find.text('Permission not granted'), findsOneWidget);
    expect(find.textContaining('Open Health Connect → App'), findsOneWidget);

    await tester.tap(find.text('Open Health Connect'));
    await tester.pumpAndSettle();
    expect(service.openSettingsCallCount, 1);
  });

  testWidgets('no heart rate found still allows continuing', (tester) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.appleHealth,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.granted,
      readResult: const HeartRateReadResult(status: HeartRateReadStatus.noData),
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 3);

    expect(find.text('No heart rate found yet'), findsOneWidget);
    expect(find.textContaining('Health → Sharing → Apps'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Heart-rate preferences'), findsOneWidget);
  });

  testWidgets('verification surfaces errors with retry', (tester) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.appleHealth,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.granted,
      readResult: const HeartRateReadResult(
        status: HeartRateReadStatus.deviceLocked,
        message: 'Unlock your iPhone and try again.',
      ),
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 3);

    expect(find.text('Unlock your iPhone'), findsOneWidget);

    service.readResult = HeartRateReadResult(
      status: HeartRateReadStatus.success,
      samples: [HeartRateSample(at: DateTime.now(), bpm: 120)],
    );
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Connection verified'), findsOneWidget);
  });

  testWidgets('write toggle requests permission and rolls back if denied', (
    tester,
  ) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.healthConnect,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.granted,
      workoutWriteAccess: false,
      requestedAccess: HealthReadAccess.granted,
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 4);

    final writeSwitch = find.widgetWithText(
      SwitchListTile,
      'Save workouts to Health Connect',
    );
    expect(tester.widget<SwitchListTile>(writeSwitch).value, isFalse);

    await tester.tap(writeSwitch);
    await tester.pumpAndSettle();

    expect(service.requestCallCount, 1);
    expect(service.lastIncludeWorkoutWrite, isTrue);
    expect(tester.widget<SwitchListTile>(writeSwitch).value, isFalse);
    expect(
      find.textContaining('Workout saving permission was not granted'),
      findsOneWidget,
    );
    expect(await readSetting(PrefKeys.healthWriteWorkouts), 'false');
  });

  testWidgets('write toggle persists when granted', (tester) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.appleHealth,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.granted,
      requestedAccess: HealthReadAccess.requested,
      workoutWriteAccess: null,
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 4);

    final writeSwitch = find.widgetWithText(
      SwitchListTile,
      'Save workouts to Apple Health',
    );
    await tester.tap(writeSwitch);
    await tester.pumpAndSettle();

    expect(tester.widget<SwitchListTile>(writeSwitch).value, isTrue);
    expect(await readSetting(PrefKeys.healthWriteWorkouts), 'true');
    expect(find.textContaining('permission was not granted'), findsNothing);
  });

  testWidgets('read heart rate toggle persists and warns when both off', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      ),
      enabled: true,
      initialStep: 4,
    );

    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Read heart rate for workouts'),
    );
    await tester.pumpAndSettle();

    expect(await readSetting(PrefKeys.healthReadHeartRate), 'false');
    expect(find.textContaining('Both heart-rate reading'), findsOneWidget);
  });

  testWidgets('turn off integration persists disabled and closes sheet', (
    tester,
  ) async {
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      ),
      enabled: true,
      initialStep: 4,
    );

    await tester.tap(find.text('Turn off health integration'));
    await tester.pumpAndSettle();

    expect(await readSetting(PrefKeys.healthEnabled), 'false');
    expect(find.text('Heart-rate preferences'), findsNothing);
  });

  testWidgets('existing setup opens directly on preferences', (tester) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.appleHealth,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.granted,
    );
    await pumpSheet(tester, service, enabled: true);

    expect(find.text('Step 5 of 5'), findsOneWidget);
    expect(find.text('Heart-rate preferences'), findsOneWidget);
  });
}
