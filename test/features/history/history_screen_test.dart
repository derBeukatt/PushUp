import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/domain/models/local_date.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';
import 'package:pushup_tracker/features/health/presentation/session_detail_sheet.dart';
import 'package:pushup_tracker/features/history/presentation/history_screen.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

Future<AppDatabase> _pumpHistory(
  WidgetTester tester, {
  FakeHealthService? service,
  bool enabled = true,
  bool readHeartRate = true,
  Future<void> Function(AppDatabase db, SavedWorkoutSession? session)? seed,
}) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 500));
    await database.close();
  });
  final health = service ?? FakeHealthService();
  if (seed != null) {
    await seed(database, null);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        healthServiceProvider.overrideWithValue(health),
        healthEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(enabled),
        ),
        healthReadHeartRateProvider.overrideWith(
          () => SavedValueNotifier<bool>(readHeartRate),
        ),
      ],
      child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
    ),
  );
  await tester.pumpAndSettle();
  return database;
}

Future<SavedWorkoutSession> _saveRecentSession(
  AppDatabase database, {
  int reps = 25,
  DateTime? startedAt,
  DateTime? endedAt,
}) async {
  final now = DateTime.now();
  final start = startedAt ?? now.subtract(const Duration(minutes: 10));
  final end = endedAt ?? start.add(const Duration(minutes: 3));
  final repo = WorkoutRepository(database);
  await repo.ensureDefaults();
  return repo.saveCompletedSession(
    startedAt: start,
    endedAt: end,
    repCount: reps,
  );
}

HeartRateSummary _summary({
  int average = 128,
  int min = 100,
  int max = 156,
  int sampleCount = 12,
  Duration coverage = const Duration(seconds: 180),
  List<HeartRateSample> samples = const [],
  Set<String> sources = const {'Apple Watch'},
  HeartRateConfidence confidence = HeartRateConfidence.high,
}) {
  return HeartRateSummary(
    averageBpm: average,
    minBpm: min,
    maxBpm: max,
    sampleCount: sampleCount,
    coverage: coverage,
    samples: samples,
    sourceNames: sources,
    confidence: confidence,
  );
}

Future<void> _saveCompleteSummary(
  AppDatabase database,
  SavedWorkoutSession saved,
) async {
  final repo = SessionHealthRepository(database);
  await repo.markPending(saved);
  final samples = [
    HeartRateSample(
      at: saved.startedAt.add(const Duration(seconds: 10)),
      bpm: 100,
      deviceModel: 'Watch',
      uuid: 'h1',
    ),
    HeartRateSample(
      at: saved.startedAt.add(const Duration(seconds: 60)),
      bpm: 128,
      deviceModel: 'Watch',
      uuid: 'h2',
    ),
    HeartRateSample(
      at: saved.startedAt.add(const Duration(seconds: 110)),
      bpm: 156,
      deviceModel: 'Watch',
      uuid: 'h3',
    ),
  ];
  await repo.saveSummary(saved.id, _summary(samples: samples), 'Apple Watch');
}

void main() {
  testWidgets('shows empty state when there are no sessions', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentSessionsProvider.overrideWith((ref) => Stream.value(const [])),
          dailyTotals7Provider.overrideWith(
            (ref) => Stream.value([
              for (var i = 6; i >= 0; i--)
                DailyTotalPoint(
                  date: LocalDate(2026, 12, 14).addDays(-i),
                  total: 0,
                ),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('History'), findsOneWidget);
    expect(find.textContaining('No workouts yet'), findsOneWidget);
    expect(find.text('Last 7 days'), findsOneWidget);
  });

  testWidgets('renders recent sessions list', (tester) async {
    final sessions = [
      WorkoutSessionRecord(
        id: 's1',
        completedAt: DateTime(2026, 12, 14, 9, 30),
        repCount: 25,
      ),
      WorkoutSessionRecord(
        id: 's2',
        completedAt: DateTime(2026, 12, 13, 18, 0),
        repCount: 10,
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentSessionsProvider.overrideWith((ref) => Stream.value(sessions)),
          dailyTotals7Provider.overrideWith(
            (ref) => Stream.value([
              for (var i = 6; i >= 0; i--)
                DailyTotalPoint(
                  date: LocalDate(2026, 12, 14).addDays(-i),
                  total: i == 0 ? 25 : 0,
                ),
            ]),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: HistoryScreen())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('25 reps'), findsOneWidget);
    expect(find.text('10 reps'), findsOneWidget);
    expect(find.textContaining('No workouts yet'), findsNothing);
  });

  testWidgets('tile shows average and max and opens the detail sheet', (
    tester,
  ) async {
    final database = await _pumpHistory(tester);
    final saved = await _saveRecentSession(database);
    await _saveCompleteSummary(database, saved);
    await tester.pumpAndSettle();

    expect(find.text('128 bpm avg · 156 max'), findsOneWidget);

    await tester.tap(find.text('25 reps'));
    await tester.pumpAndSettle();

    expect(find.byType(SessionDetailSheet), findsOneWidget);
    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.text('128 bpm'), findsOneWidget);
    expect(find.text('100 bpm'), findsOneWidget);
    expect(find.text('156 bpm'), findsOneWidget);
    expect(find.text('3m 00s coverage · 12 samples'), findsOneWidget);
    expect(find.text('Source: Apple Watch'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
  });

  testWidgets('tile shows syncing state for pending and fetching rows', (
    tester,
  ) async {
    final database = await _pumpHistory(tester);
    final saved = await _saveRecentSession(database);
    final repo = SessionHealthRepository(database);
    await repo.markPending(saved);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Heart rate syncing…'), findsOneWidget);

    await repo.markFetching(saved.id);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Heart rate syncing…'), findsOneWidget);
  });

  testWidgets('tile shows no-data copy', (tester) async {
    final database = await _pumpHistory(tester);
    final saved = await _saveRecentSession(database);
    final repo = SessionHealthRepository(database);
    await repo.markPending(saved);
    await repo.saveNoData(saved.id, attempts: 4);
    await tester.pumpAndSettle();

    expect(find.text('No heart rate recorded'), findsOneWidget);
  });

  testWidgets('tile shows unavailable copy for denied rows', (tester) async {
    final database = await _pumpHistory(tester);
    final saved = await _saveRecentSession(database);
    final repo = SessionHealthRepository(database);
    await repo.savePermissionDenied(saved.id);
    await tester.pumpAndSettle();

    expect(find.text('Heart rate unavailable'), findsOneWidget);
  });

  testWidgets('hides heart-rate UI when the integration is disabled', (
    tester,
  ) async {
    final database = await _pumpHistory(tester, enabled: false);
    final saved = await _saveRecentSession(database);
    await _saveCompleteSummary(database, saved);
    await tester.pumpAndSettle();

    expect(find.textContaining('bpm avg'), findsNothing);

    await tester.tap(find.text('25 reps'));
    await tester.pumpAndSettle();
    expect(find.byType(SessionDetailSheet), findsOneWidget);
    expect(find.text('Heart rate'), findsNothing);
  });

  testWidgets('opening history backfills a missing heart-rate row', (
    tester,
  ) async {
    final now = DateTime.now();
    final start = now.subtract(const Duration(minutes: 10));
    final end = start.add(const Duration(minutes: 3));
    final service = FakeHealthService()
      ..setSamples([
        HeartRateSample(
          at: start.add(const Duration(seconds: 10)),
          bpm: 120,
          sourceName: 'Watch',
          deviceModel: 'Watch',
          uuid: 'a',
        ),
        HeartRateSample(
          at: start.add(const Duration(seconds: 40)),
          bpm: 140,
          sourceName: 'Watch',
          deviceModel: 'Watch',
          uuid: 'b',
        ),
      ]);
    await _pumpHistory(
      tester,
      service: service,
      seed: (database, _) async {
        await _saveRecentSession(
          database,
          startedAt: start,
          endedAt: end,
          reps: 12,
        );
      },
    );

    expect(service.readCallCount, 1);
    expect(find.text('133 bpm avg · 140 max'), findsOneWidget);
  });
}
