import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/database_provider.dart';
import '../../../data/repositories/workout_repository_provider.dart';
import '../../settings/presentation/settings_providers.dart';
import '../data/health_service.dart';
import '../data/health_service_provider.dart';
import '../data/heart_rate_sync_controller.dart';
import '../data/session_health_repository.dart';
import '../data/workout_export_controller.dart';
import '../data/workout_export_repository.dart';
import '../domain/health_availability.dart';
import '../domain/health_connection_state.dart';
import '../domain/health_read_access.dart';
import '../domain/heart_rate_summary.dart';

/// Injectable clock for health sync scheduling (overridden in tests).
final healthClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Database-backed access to imported heart-rate summaries and samples.
final sessionHealthRepositoryProvider = Provider<SessionHealthRepository>((
  ref,
) {
  return SessionHealthRepository(
    ref.watch(databaseProvider),
    now: ref.watch(healthClockProvider),
  );
});

/// Live sync state for one workout session.
final sessionHeartRateEntryProvider =
    StreamProvider.family<HeartRateSyncEntry?, String>((ref, sessionId) {
      return ref.watch(sessionHealthRepositoryProvider).watchEntry(sessionId);
    });

/// Live completed heart-rate summary for one workout session.
final sessionHeartRateSummaryProvider =
    StreamProvider.family<HeartRateSummary?, String>((ref, sessionId) {
      return ref.watch(sessionHealthRepositoryProvider).watchSummary(sessionId);
    });

/// Foreground heart-rate sync orchestrator.
final heartRateSyncControllerProvider = Provider<HeartRateSyncController>((
  ref,
) {
  final clock = ref.watch(healthClockProvider);
  return HeartRateSyncController(
    repository: ref.watch(sessionHealthRepositoryProvider),
    healthService: ref.watch(healthServiceProvider),
    isEnabled: () => ref.read(healthEnabledProvider),
    readHeartRateEnabled: () => ref.read(healthReadHeartRateProvider),
    backfillDays: () => ref.read(healthBackfillDaysProvider),
    now: clock,
    onSynced: (at) {
      ref.read(healthLastSyncAtProvider.notifier).set(at);
      ref.read(healthConnectionProvider.notifier).markDataSeen(at);
      final repo = ref.read(workoutRepositoryProvider);
      unawaited(
        repo.saveSetting(
          PrefKeys.healthLastSyncAt,
          at.toUtc().toIso8601String(),
        ),
      );
    },
  );
});

/// Database-backed status for optional workout export.
final workoutExportRepositoryProvider = Provider<WorkoutExportRepository>((
  ref,
) {
  return WorkoutExportRepository(
    ref.watch(databaseProvider),
    now: ref.watch(healthClockProvider),
  );
});

/// Foreground retry orchestration for optional workout export.
final workoutExportControllerProvider = Provider<WorkoutExportController>((
  ref,
) {
  final clock = ref.watch(healthClockProvider);
  return WorkoutExportController(
    repository: ref.watch(workoutExportRepositoryProvider),
    healthService: ref.watch(healthServiceProvider),
    isEnabled: () => ref.read(healthEnabledProvider),
    writeWorkouts: () => ref.read(healthWriteWorkoutsProvider),
    now: clock,
    onExported: (at) {
      ref.read(healthLastSyncAtProvider.notifier).set(at);
      final repo = ref.read(workoutRepositoryProvider);
      unawaited(
        repo.saveSetting(
          PrefKeys.healthLastSyncAt,
          at.toUtc().toIso8601String(),
        ),
      );
    },
  );
});

/// Platform connection snapshot, refreshed on settings open, app resume, and
/// after permission requests.
final healthConnectionProvider =
    AsyncNotifierProvider<HealthConnectionNotifier, HealthConnectionState>(
      HealthConnectionNotifier.new,
    );

class HealthConnectionNotifier extends AsyncNotifier<HealthConnectionState> {
  @override
  Future<HealthConnectionState> build() async {
    final service = ref.watch(healthServiceProvider);
    return _load(service);
  }

  Future<HealthConnectionState> _load(HealthService service) async {
    try {
      await service.configure();
    } catch (_) {
      // configure is best-effort; availability still reports the failure.
    }

    HealthAvailability availability;
    try {
      availability = await service.checkAvailability();
    } catch (_) {
      availability = HealthAvailability.unavailable;
    }

    HealthReadAccess access;
    try {
      access = await service.checkReadAccess();
    } catch (_) {
      access = HealthReadAccess.unknown;
    }

    bool? workoutWrite;
    try {
      workoutWrite = await service.hasWorkoutWriteAccess();
    } catch (_) {
      workoutWrite = null;
    }

    return HealthConnectionState(
      provider: service.kind,
      availability: availability,
      access: access,
      workoutWriteGranted: workoutWrite,
      lastCheckedAt: DateTime.now(),
    );
  }

  /// Re-checks the platform without caching permission state as truth.
  Future<void> refresh() async {
    final service = ref.read(healthServiceProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _load(service));
  }

  /// Shows the system permission sheet and refreshes the connection state.
  Future<HealthReadAccess> requestAccess({
    required bool includeWorkoutWrite,
  }) async {
    final service = ref.read(healthServiceProvider);
    HealthReadAccess result;
    try {
      result = await service.requestReadAccess(
        includeWorkoutWrite: includeWorkoutWrite,
      );
    } catch (_) {
      result = HealthReadAccess.denied;
    }
    await refresh();
    return result;
  }

  /// Called after a successful read. On iOS this is the only way to infer that
  /// read access is actually granted.
  void markDataSeen(DateTime at) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(
      current.copyWith(
        lastDataSeenAt: at,
        access:
            current.access == HealthReadAccess.unknown ||
                current.access == HealthReadAccess.requested
            ? HealthReadAccess.granted
            : current.access,
      ),
    );
  }
}
