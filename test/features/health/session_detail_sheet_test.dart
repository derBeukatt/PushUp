import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository.dart';
import 'package:pushup_tracker/domain/models/workout_session_record.dart';
import 'package:pushup_tracker/features/health/data/fake_health_service.dart';
import 'package:pushup_tracker/features/health/data/health_service_provider.dart';
import 'package:pushup_tracker/features/health/data/session_health_repository.dart';
import 'package:pushup_tracker/features/health/domain/health_availability.dart';
import 'package:pushup_tracker/features/health/domain/health_provider_kind.dart';
import 'package:pushup_tracker/features/health/domain/health_read_access.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';
import 'package:pushup_tracker/features/health/presentation/session_detail_sheet.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';

class _DetailFixture {
  _DetailFixture({
    required this.database,
    required this.saved,
    required this.record,
    required this.service,
  });

  final AppDatabase database;
  final SavedWorkoutSession saved;
  final WorkoutSessionRecord record;
  final FakeHealthService service;
}

final _rawStart = DateTime.now().subtract(const Duration(minutes: 30));
final _start = DateTime(
  _rawStart.year,
  _rawStart.month,
  _rawStart.day,
  _rawStart.hour,
  _rawStart.minute,
  _rawStart.second,
);
final _end = _start.add(const Duration(minutes: 3));

Future<({SavedWorkoutSession saved, WorkoutSessionRecord record})> _seedSession(
  AppDatabase database, {
  int reps = 20,
}) async {
  final workouts = WorkoutRepository(database);
  await workouts.ensureDefaults();
  final saved = await workouts.saveCompletedSession(
    startedAt: _start,
    endedAt: _end,
    repCount: reps,
  );
  final record = WorkoutSessionRecord(
    id: saved.id,
    completedAt: saved.endedAt,
    repCount: saved.repCount,
    startedAt: saved.startedAt,
    durationSeconds: saved.endedAt.difference(saved.startedAt).inSeconds,
  );
  return (saved: saved, record: record);
}

Future<_DetailFixture> _pumpDetail(
  WidgetTester tester, {
  FakeHealthService? service,
  bool enabled = true,
  bool readHeartRate = true,
  required Future<void> Function(
    AppDatabase database,
    SavedWorkoutSession saved,
    SessionHealthRepository health,
  )?
  seed,
}) async {
  final database = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 500));
    await database.close();
  });
  final healthService = service ?? FakeHealthService();
  final session = await _seedSession(database);
  if (seed != null) {
    await seed(database, session.saved, SessionHealthRepository(database));
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        healthServiceProvider.overrideWithValue(healthService),
        healthEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(enabled),
        ),
        healthReadHeartRateProvider.overrideWith(
          () => SavedValueNotifier<bool>(readHeartRate),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(body: SessionDetailSheet(session: session.record)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return _DetailFixture(
    database: database,
    saved: session.saved,
    record: session.record,
    service: healthService,
  );
}

List<HeartRateSample> _samples(
  List<(int offsetSeconds, int bpm)> values, {
  String? uuidPrefix,
}) {
  return [
    for (var i = 0; i < values.length; i++)
      HeartRateSample(
        at: _start.add(Duration(seconds: values[i].$1)),
        bpm: values[i].$2,
        sourceName: 'Watch',
        deviceModel: 'Watch',
        uuid: '${uuidPrefix ?? 's'}$i',
      ),
  ];
}

HeartRateSummary _summary({
  int average = 132,
  int min = 110,
  int max = 155,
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

void main() {
  testWidgets('shows summary values, sources, sparkline, and semantics', (
    tester,
  ) async {
    await _pumpDetail(
      tester,
      seed: (database, saved, health) async {
        await health.markPending(saved);
        await health.saveSummary(
          saved.id,
          _summary(
            samples: _samples([(10, 110), (60, 132), (110, 155)]),
            sources: const {'Apple Watch', 'Pixel Watch'},
          ),
          'Apple Watch, Pixel Watch',
        );
      },
    );

    expect(find.text('Heart rate'), findsOneWidget);
    expect(find.text('132 bpm'), findsOneWidget);
    expect(find.text('110 bpm'), findsOneWidget);
    expect(find.text('155 bpm'), findsOneWidget);
    expect(find.text('3m 00s coverage · 12 samples'), findsOneWidget);
    expect(find.text('Source: Apple Watch, Pixel Watch'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        'Heart rate over time. Average 132 bpm, minimum 110 bpm, '
        'maximum 155 bpm.',
      ),
      findsOneWidget,
    );
    expect(find.text('Refresh heart rate'), findsOneWidget);
    expect(find.text('Limited data'), findsNothing);
  });

  testWidgets('shows limited data and sparse-series copy for low confidence', (
    tester,
  ) async {
    await _pumpDetail(
      tester,
      seed: (database, saved, health) async {
        await health.saveSummary(
          saved.id,
          _summary(
            sampleCount: 1,
            coverage: const Duration(seconds: 30),
            samples: _samples([(10, 110)]),
            confidence: HeartRateConfidence.low,
          ),
          'Apple Watch',
        );
      },
    );

    expect(find.text('Limited data'), findsOneWidget);
    expect(find.text('Not enough samples for a chart.'), findsOneWidget);
    expect(find.byType(LineChart), findsNothing);
  });

  testWidgets('missing row offers a one-off fetch that populates the summary', (
    tester,
  ) async {
    final service = FakeHealthService()
      ..setSamples(_samples([(10, 125), (50, 145)]));
    final fixture = await _pumpDetail(tester, service: service, seed: null);

    expect(
      find.text('Heart rate was not fetched for this workout'),
      findsOneWidget,
    );
    expect(find.text('Fetch heart rate for this workout'), findsOneWidget);

    await tester.tap(find.text('Fetch heart rate for this workout'));
    await tester.pumpAndSettle();

    expect(fixture.service.readCallCount, 1);
    expect(fixture.service.lastReadStart, fixture.saved.startedAt);
    expect(fixture.service.lastReadEnd, fixture.saved.endedAt);
    expect(find.text('137 bpm'), findsOneWidget);
    expect(find.text('145 bpm'), findsOneWidget);
    expect(find.textContaining('127 bpm'), findsNothing);
    expect(find.text('Fetch heart rate for this workout'), findsNothing);
  });

  testWidgets('no-data state explains sparse coverage and refreshes', (
    tester,
  ) async {
    final service = FakeHealthService()
      ..setSamples(_samples([(10, 130), (70, 150)]));
    final fixture = await _pumpDetail(
      tester,
      service: service,
      seed: (database, saved, health) async {
        await health.markPending(saved);
        await health.saveNoData(saved.id, attempts: 4);
      },
    );

    expect(
      find.text('No heart rate recorded for this workout'),
      findsOneWidget,
    );
    expect(find.textContaining('watch workout or chest strap'), findsOneWidget);
    expect(find.text('Refresh heart rate'), findsOneWidget);

    await tester.tap(find.text('Refresh heart rate'));
    await tester.pumpAndSettle();

    expect(fixture.service.readCallCount, 1);
    expect(find.text('140 bpm'), findsOneWidget);
    expect(find.text('Refresh heart rate'), findsOneWidget);
    expect(find.text('No heart rate recorded for this workout'), findsNothing);
  });

  testWidgets('permission-denied row shows recovery copy', (tester) async {
    await _pumpDetail(
      tester,
      seed: (database, saved, health) async {
        await health.savePermissionDenied(saved.id);
      },
    );

    expect(
      find.text(
        'Heart-rate permission is needed. Reconnect in Settings → '
        'Health to allow access, then refresh.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('hides heart-rate section when integration is disabled', (
    tester,
  ) async {
    await _pumpDetail(
      tester,
      enabled: false,
      seed: (database, saved, health) async {
        await health.saveSummary(saved.id, _summary(), 'Apple Watch');
      },
    );

    expect(find.text('20 reps'), findsOneWidget);
    expect(find.text('Heart rate'), findsNothing);
    expect(find.text('132 bpm'), findsNothing);
    expect(find.text('Refresh heart rate'), findsNothing);
  });

  testWidgets('hides heart-rate section on unsupported platforms', (
    tester,
  ) async {
    await _pumpDetail(
      tester,
      service: FakeHealthService(
        kind: HealthProviderKind.unsupported,
        availability: HealthAvailability.unsupportedDevice,
        readAccess: HealthReadAccess.notRequested,
      ),
      seed: (database, saved, health) async {
        await health.saveSummary(saved.id, _summary(), 'Apple Watch');
      },
    );

    expect(find.text('20 reps'), findsOneWidget);
    expect(find.text('Heart rate'), findsNothing);
  });
}
