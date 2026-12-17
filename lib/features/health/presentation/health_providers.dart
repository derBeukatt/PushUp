import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/health_service.dart';
import '../data/health_service_provider.dart';
import '../domain/health_availability.dart';
import '../domain/health_connection_state.dart';
import '../domain/health_read_access.dart';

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
