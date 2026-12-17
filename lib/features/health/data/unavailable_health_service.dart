import '../domain/health_availability.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import 'health_service.dart';

/// Used on platforms without health support (web/desktop). Keeps the rest of
/// the app free of platform checks.
class UnavailableHealthService implements HealthService {
  const UnavailableHealthService({
    this.kind = HealthProviderKind.unsupported,
    this.availability = HealthAvailability.unsupportedDevice,
  });

  @override
  final HealthProviderKind kind;

  final HealthAvailability availability;

  @override
  Future<void> configure() async {}

  @override
  Future<HealthAvailability> checkAvailability() async => availability;

  @override
  Future<HealthReadAccess> checkReadAccess() async =>
      HealthReadAccess.notRequested;

  @override
  Future<bool?> hasWorkoutWriteAccess() async => false;

  @override
  Future<HealthReadAccess> requestReadAccess({
    required bool includeWorkoutWrite,
  }) async => HealthReadAccess.denied;

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    return const HeartRateReadResult(
      status: HeartRateReadStatus.unavailable,
      message: 'Health data is not available on this platform.',
    );
  }

  @override
  Future<DateTime?> latestHeartRateTimestamp() async => null;

  @override
  Future<void> openSystemSettings() async {}

  @override
  Future<void> installHealthConnect() async {}

  @override
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  }) async => false;
}
