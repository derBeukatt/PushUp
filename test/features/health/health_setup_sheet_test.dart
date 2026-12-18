import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_provider_kind.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';
import 'package:pushup_tracker/features/health/presentation/health_setup_sheet.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

class _ScriptedHealthService extends FakeHealthService {
  _ScriptedHealthService({required this.reads})
    : super(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      );

  final List<Future<HeartRateReadResult> Function(DateTime start, DateTime end)>
  reads;
  int _nextRead = 0;

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) {
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    final index = _nextRead++;
    if (index >= reads.length) {
      return Future.value(
        const HeartRateReadResult(status: HeartRateReadStatus.noData),
      );
    }
    return reads[index](start, end);
  }
}

HeartRateReadResult _successAt(DateTime start, DateTime end, int bpm) {
  return HeartRateReadResult(
    status: HeartRateReadStatus.success,
    samples: [
      HeartRateSample(
        at: start.add(end.difference(start) ~/ 2),
        bpm: bpm,
        deviceModel: 'Watch',
        uuid: 'hr-$bpm',
      ),
    ],
  );
}

void main() {
  late AppDatabase database;

  Future<void> pumpSheet(
    WidgetTester tester,
    FakeHealthService service, {
    bool enabled = false,
    bool readHeartRate = true,
    bool writeWorkouts = false,
    int? initialStep,
    Future<void> Function(AppDatabase database)? seed,
  }) async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 500));
      await database.close();
    });
    if (seed != null) await seed(database);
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

  testWidgets('value/privacy step links to the privacy policy', (tester) async {
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        readAccess: HealthReadAccess.notRequested,
      ),
    );

    await tester.tap(find.text('Read privacy policy'));
    await tester.pumpAndSettle();

    expect(find.text('PushUp Tracker privacy policy'), findsOneWidget);
    expect(find.text('Your workouts stay on this device'), findsOneWidget);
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

  testWidgets('iOS failed permission request explains HealthKit visibility', (
    tester,
  ) async {
    final service = FakeHealthService(
      kind: HealthProviderKind.appleHealth,
      availability: HealthAvailability.available,
      readAccess: HealthReadAccess.unknown,
      requestedAccess: HealthReadAccess.denied,
    );
    await pumpSheet(tester, service, enabled: true, initialStep: 2);

    await tester.tap(find.text('Allow Apple Health access'));
    await tester.pumpAndSettle();

    expect(find.text('Permission not granted'), findsOneWidget);
    expect(
      find.textContaining('did not complete the permission request'),
      findsOneWidget,
    );
    expect(
      find.textContaining('not listed in Health → Sharing → Apps'),
      findsOneWidget,
    );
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

    await tester.ensureVisible(find.text('Turn off health integration'));
    await tester.pumpAndSettle();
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

  testWidgets('Sync past workouts shows progress and completes backfill', (
    tester,
  ) async {
    late SavedWorkoutSession newer;
    late SavedWorkoutSession older;
    final secondRead = Completer<HeartRateReadResult>();
    final service = _ScriptedHealthService(
      reads: [
        (start, end) => Future.value(_successAt(start, end, 140)),
        (start, end) => secondRead.future,
      ],
    );

    await pumpSheet(
      tester,
      service,
      enabled: true,
      initialStep: 4,
      seed: (database) async {
        final workouts = WorkoutRepository(database);
        await workouts.ensureDefaults();
        final now = DateTime.now();
        final olderStart = now.subtract(const Duration(minutes: 40));
        older = await workouts.saveCompletedSession(
          startedAt: olderStart,
          endedAt: olderStart.add(const Duration(minutes: 3)),
          repCount: 12,
        );
        final newerStart = now.subtract(const Duration(minutes: 10));
        newer = await workouts.saveCompletedSession(
          startedAt: newerStart,
          endedAt: newerStart.add(const Duration(minutes: 3)),
          repCount: 18,
        );
      },
    );
    await tester.ensureVisible(find.text('Sync past workouts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync past workouts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(service.readCallCount, 2);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Synced 1 of 2 workouts'), findsOneWidget);

    secondRead.complete(
      _successAt(service.lastReadStart!, service.lastReadEnd!, 150),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Synced 2 of 2 workouts.'), findsOneWidget);
    final health = SessionHealthRepository(database);
    expect(
      (await health.getEntry(newer.id))?.status,
      HeartRateSyncStatus.complete,
    );
    expect(
      (await health.getEntry(older.id))?.status,
      HeartRateSyncStatus.complete,
    );
    expect((await health.getSummary(newer.id))?.averageBpm, 140);
    expect((await health.getSummary(older.id))?.averageBpm, 150);
  });

  testWidgets('Clear imported heart rate data requires confirmation', (
    tester,
  ) async {
    late SavedWorkoutSession saved;
    await pumpSheet(
      tester,
      FakeHealthService(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      ),
      enabled: true,
      initialStep: 4,
      seed: (database) async {
        final workouts = WorkoutRepository(database);
        await workouts.ensureDefaults();
        final now = DateTime.now();
        saved = await workouts.saveCompletedSession(
          startedAt: now.subtract(const Duration(minutes: 10)),
          endedAt: now.subtract(const Duration(minutes: 7)),
          repCount: 20,
        );
        final health = SessionHealthRepository(database);
        await health.markPending(saved);
        await health.saveSummary(
          saved.id,
          HeartRateSummary(
            averageBpm: 130,
            minBpm: 110,
            maxBpm: 150,
            sampleCount: 3,
            coverage: const Duration(seconds: 90),
            samples: const [],
            sourceNames: const {'Apple Watch'},
            confidence: HeartRateConfidence.low,
          ),
          'Apple Watch',
        );
      },
    );

    await tester.ensureVisible(find.text('Clear imported heart rate data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear imported heart rate data'));
    await tester.pumpAndSettle();

    expect(find.text('Clear imported heart rate data?'), findsOneWidget);
    expect(
      find.textContaining('data in Apple Health or Health Connect are not'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final health = SessionHealthRepository(database);
    expect(await health.getEntry(saved.id), isNotNull);

    await tester.ensureVisible(find.text('Clear imported heart rate data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear imported heart rate data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear data'));
    await tester.pumpAndSettle();

    expect(await health.getEntry(saved.id), isNull);
    expect(await health.getSummary(saved.id), isNull);
    expect(find.text('Imported heart rate data cleared.'), findsOneWidget);
  });
}
