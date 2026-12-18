import 'dart:async';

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
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sync_status.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

class _WindowHealthService extends FakeHealthService {
  _WindowHealthService({this.bpm = 132, this.hang = false});

  final int bpm;
  final bool hang;
  Completer<HeartRateReadResult>? pendingRead;

  HeartRateReadResult _resultAt(DateTime at, int value) {
    return HeartRateReadResult(
      status: HeartRateReadStatus.success,
      samples: [
        HeartRateSample(
          at: at,
          bpm: value,
          sourceName: 'Watch',
          deviceModel: 'Watch',
          uuid: 'hr-$value',
        ),
      ],
    );
  }

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) {
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    if (hang) {
      final completer = Completer<HeartRateReadResult>();
      pendingRead = completer;
      return completer.future;
    }
    return Future.value(_resultAt(start, bpm));
  }

  void completePending() {
    pendingRead!.complete(_resultAt(lastReadStart!, bpm));
  }
}

Future<AppDatabase> _pumpWorkout(
  WidgetTester tester,
  FakeHealthService service, {
  bool enabled = true,
  bool readHeartRate = true,
}) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  await WorkoutRepository(database).ensureDefaults();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 500));
    await database.close();
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        healthServiceProvider.overrideWithValue(service),
        savedRepCountingModeProvider.overrideWith(
          () => SavedValueNotifier<RepCountingMode>(RepCountingMode.manual),
        ),
        healthEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(enabled),
        ),
        healthReadHeartRateProvider.overrideWith(
          () => SavedValueNotifier<bool>(readHeartRate),
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const WorkoutScreen(),
                  ),
                ),
                child: const Text('Open workout'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open workout'));
  await tester.pumpAndSettle();
  return database;
}

Future<void> _finishWorkout(WidgetTester tester, {bool addRep = true}) async {
  if (addRep) {
    await tester.tap(find.text('+1 rep'));
    await tester.pump();
  }
  await tester.tap(find.text('Finish'));
}

void main() {
  testWidgets('completed workout enqueues sync and shows average HR', (
    tester,
  ) async {
    final service = _WindowHealthService(bpm: 132);
    final database = await _pumpWorkout(tester, service);

    await _finishWorkout(tester);
    await tester.pumpAndSettle();

    expect(find.text('Open workout'), findsOneWidget);
    expect(service.readCallCount, 1);
    expect(find.text('Workout saved · Avg HR 132 bpm'), findsOneWidget);
    final sessions = await database.select(database.workoutSessions).get();
    expect(sessions, hasLength(1));
    final health = SessionHealthRepository(database);
    expect(
      (await health.getEntry(sessions.single.id))?.status,
      HeartRateSyncStatus.complete,
    );
    expect((await health.getSummary(sessions.single.id))?.averageBpm, 132);
  });

  testWidgets('navigation is not blocked while the health read hangs', (
    tester,
  ) async {
    final service = _WindowHealthService(bpm: 133, hang: true);
    await _pumpWorkout(tester, service);

    await _finishWorkout(tester);
    await tester.pumpAndSettle();

    expect(find.byType(WorkoutScreen), findsNothing);
    expect(find.text('Open workout'), findsOneWidget);
    expect(find.text('Workout saved. Fetching heart rate…'), findsOneWidget);
    expect(service.pendingRead, isNotNull);

    service.completePending();
    await tester.pumpAndSettle();

    expect(find.text('Workout saved. Fetching heart rate…'), findsNothing);
    expect(find.text('Workout saved · Avg HR 133 bpm'), findsOneWidget);
  });

  testWidgets('shows no-data copy when the read finds no samples', (
    tester,
  ) async {
    final service = FakeHealthService();
    final database = await _pumpWorkout(tester, service);

    await _finishWorkout(tester);
    await tester.pumpAndSettle();

    expect(find.text('Open workout'), findsOneWidget);
    expect(service.readCallCount, 1);
    expect(
      find.text('Workout saved. No heart rate found for this workout.'),
      findsOneWidget,
    );
    final sessions = await database.select(database.workoutSessions).get();
    expect(
      (await SessionHealthRepository(database).getEntry(sessions.single.id))
          ?.status,
      HeartRateSyncStatus.noData,
    );
  });

  testWidgets('disabled integration keeps the plain saved snackbar', (
    tester,
  ) async {
    final service = _WindowHealthService(bpm: 132);
    await _pumpWorkout(tester, service, enabled: false);

    await _finishWorkout(tester);
    await tester.pumpAndSettle();

    expect(find.text('Open workout'), findsOneWidget);
    expect(find.text('Workout saved.'), findsOneWidget);
    expect(find.textContaining('heart rate'), findsNothing);
    expect(service.configureCallCount, 0);
    expect(service.readCallCount, 0);
  });

  testWidgets('discarded workout does not enqueue health sync', (tester) async {
    final service = _WindowHealthService(bpm: 132);
    final database = await _pumpWorkout(tester, service);

    await _finishWorkout(tester, addRep: false);
    await tester.pumpAndSettle();

    expect(find.text('Open workout'), findsOneWidget);
    expect(find.text('Workout discarded (no reps).'), findsOneWidget);
    expect(service.configureCallCount, 0);
    expect(service.readCallCount, 0);
    expect(await database.select(database.workoutSessions).get(), isEmpty);
  });
}
