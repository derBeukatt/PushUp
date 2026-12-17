import '../domain/health_availability.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import '../domain/heart_rate_sample.dart';
import 'health_service.dart';

/// Programmable test double used by unit, repository, and widget tests.
class FakeHealthService implements HealthService {
  FakeHealthService({
    this.kind = HealthProviderKind.appleHealth,
    this.availability = HealthAvailability.available,
    this.readAccess = HealthReadAccess.granted,
    this.workoutWriteAccess = false,
    this.requestedAccess = HealthReadAccess.granted,
    this.readResult = const HeartRateReadResult(
      status: HeartRateReadStatus.noData,
    ),
    this.latestTimestamp,
    this.writeResult = true,
  });

  @override
  HealthProviderKind kind;

  HealthAvailability availability;
  HealthReadAccess readAccess;
  bool? workoutWriteAccess;
  HealthReadAccess requestedAccess;
  HeartRateReadResult readResult;
  DateTime? latestTimestamp;
  bool writeResult;

  int configureCallCount = 0;
  int availabilityCallCount = 0;
  int readAccessCallCount = 0;
  int requestCallCount = 0;
  int readCallCount = 0;
  int latestCallCount = 0;
  int openSettingsCallCount = 0;
  int installCallCount = 0;
  int writeCallCount = 0;

  DateTime? lastReadStart;
  DateTime? lastReadEnd;
  DateTime? lastWriteStart;
  DateTime? lastWriteEnd;
  String? lastWriteSessionId;
  bool lastIncludeWorkoutWrite = false;

  @override
  Future<void> configure() async {
    configureCallCount++;
  }

  @override
  Future<HealthAvailability> checkAvailability() async {
    availabilityCallCount++;
    return availability;
  }

  @override
  Future<HealthReadAccess> checkReadAccess() async {
    readAccessCallCount++;
    return readAccess;
  }

  @override
  Future<bool?> hasWorkoutWriteAccess() async => workoutWriteAccess;

  @override
  Future<HealthReadAccess> requestReadAccess({
    required bool includeWorkoutWrite,
  }) async {
    requestCallCount++;
    lastIncludeWorkoutWrite = includeWorkoutWrite;
    readAccess = requestedAccess;
    return requestedAccess;
  }

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    readCallCount++;
    lastReadStart = start;
    lastReadEnd = end;
    return readResult;
  }

  @override
  Future<DateTime?> latestHeartRateTimestamp() async {
    latestCallCount++;
    return latestTimestamp;
  }

  @override
  Future<void> openSystemSettings() async {
    openSettingsCallCount++;
  }

  @override
  Future<void> installHealthConnect() async {
    installCallCount++;
  }

  @override
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  }) async {
    writeCallCount++;
    lastWriteStart = start;
    lastWriteEnd = end;
    lastWriteSessionId = sessionId;
    return writeResult;
  }

  /// Convenience for tests that need a successful read.
  void setSamples(List<HeartRateSample> samples) {
    readResult = HeartRateReadResult(
      status: samples.isEmpty
          ? HeartRateReadStatus.noData
          : HeartRateReadStatus.success,
      samples: samples,
    );
  }
}
