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
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';
import 'package:pushup_tracker/features/health/presentation/health_settings_section.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

class _DeferredHealthService extends FakeHealthService {
  _DeferredHealthService()
    : super(
        kind: HealthProviderKind.appleHealth,
        availability: HealthAvailability.available,
        readAccess: HealthReadAccess.granted,
      );

  final readCompleter = Completer<HeartRateReadResult>();

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) {
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    return readCompleter.future;
  }
}

Future<AppDatabase> _pumpSection(
  WidgetTester tester,
  FakeHealthService service, {
  bool enabled = true,
  bool readHeartRate = true,
  bool writeWorkouts = false,
  Future<void> Function(AppDatabase database)? seed,
}) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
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
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: HealthSettingsSection()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return database;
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

  testWidgets('Sync now triggers the controller and shows progress', (
    tester,
  ) async {
    final service = _DeferredHealthService();
    late SavedWorkoutSession saved;
    final database = await _pumpSection(
      tester,
      service,
      seed: (database) async {
        final workouts = WorkoutRepository(database);
        await workouts.ensureDefaults();
        final now = DateTime.now();
        final start = now.subtract(const Duration(minutes: 10));
        saved = await workouts.saveCompletedSession(
          startedAt: start,
          endedAt: start.add(const Duration(minutes: 3)),
          repCount: 15,
        );
      },
    );

    await tester.tap(find.text('Sync now'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(service.readCallCount, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Checking recent workouts…'), findsOneWidget);

    service.readCompleter.complete(
      HeartRateReadResult(
        status: HeartRateReadStatus.success,
        samples: [
          HeartRateSample(
            at: service.lastReadStart!.add(const Duration(minutes: 1)),
            bpm: 142,
            deviceModel: 'Watch',
            uuid: 'hr-1',
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Synced 1 of 1 workouts.'), findsOneWidget);
    final health = SessionHealthRepository(database);
    final entry = await health.getEntry(saved.id);
    expect(entry?.status, HeartRateSyncStatus.complete);
    final summary = await health.getSummary(saved.id);
    expect(summary?.averageBpm, 142);
  });
}
