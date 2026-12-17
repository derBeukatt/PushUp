import '../domain/health_availability.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import '../domain/heart_rate_sample.dart';

/// Outcome of a heart-rate read.
enum HeartRateReadStatus {
  success,
  noData,
  permissionDenied,
  unavailable,
  deviceLocked,

  /// iOS: HealthKit cannot return data while the device is locked.
  error,
}

class HeartRateReadResult {
  const HeartRateReadResult({
    required this.status,
    this.samples = const [],
    this.message,
  });

  final HeartRateReadStatus status;
  final List<HeartRateSample> samples;
  final String? message;
}

/// Platform-agnostic health integration used by the rest of the app.
///
/// Implementations must catch all plugin exceptions and convert them into
/// domain statuses; raw platform strings must never reach the UI.
abstract interface class HealthService {
  HealthProviderKind get kind;

  /// Configure the underlying plugin once. Must not show any UI.
  Future<void> configure();

  Future<HealthAvailability> checkAvailability();

  /// Reads the current read-permission state without prompting.
  Future<HealthReadAccess> checkReadAccess();

  /// Whether workout export (write) access is granted. Null when the platform
  /// does not reveal it, as on iOS.
  Future<bool?> hasWorkoutWriteAccess();

  /// Shows the system permission sheet.
  ///
  /// [includeWorkoutWrite] is true only when the user enabled workout export.
  Future<HealthReadAccess> requestReadAccess({
    required bool includeWorkoutWrite,
  });

  /// Reads heart rate samples in the supplied wall-clock window.
  ///
  /// Implementations may pad the query internally, but must return only
  /// samples that belong to the requested workout window.
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  });

  /// Used by the "Test connection" action and to detect late-arriving data.
  Future<DateTime?> latestHeartRateTimestamp();

  /// Opens the platform health settings/permission screen where possible.
  Future<void> openSystemSettings();

  /// Android: opens the store listing to install or update Health Connect.
  Future<void> installHealthConnect();

  /// Writes a completed workout back to the platform. Returns false when the
  /// platform refuses or the write fails.
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  });
}
