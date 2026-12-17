import 'health_availability.dart';
import 'health_provider_kind.dart';
import 'health_read_access.dart';

/// Snapshot of the platform health connection, derived from the platform on
/// each check rather than cached as truth.
class HealthConnectionState {
  const HealthConnectionState({
    required this.provider,
    required this.availability,
    required this.access,
    this.lastCheckedAt,
    this.lastDataSeenAt,
    this.workoutWriteGranted,
    this.message,
  });

  final HealthProviderKind provider;
  final HealthAvailability availability;
  final HealthReadAccess access;
  final DateTime? lastCheckedAt;
  final DateTime? lastDataSeenAt;

  /// Whether workout export has been granted. Null when the platform does not
  /// reveal it (iOS) or it has not been checked.
  final bool? workoutWriteGranted;
  final String? message;

  bool get isSupportedPlatform =>
      provider != HealthProviderKind.unsupported && !availability.isUnsupported;

  HealthConnectionState copyWith({
    HealthProviderKind? provider,
    HealthAvailability? availability,
    HealthReadAccess? access,
    DateTime? lastCheckedAt,
    DateTime? lastDataSeenAt,
    bool? workoutWriteGranted,
    String? message,
    bool clearMessage = false,
    bool clearWorkoutWriteGranted = false,
  }) {
    return HealthConnectionState(
      provider: provider ?? this.provider,
      availability: availability ?? this.availability,
      access: access ?? this.access,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      lastDataSeenAt: lastDataSeenAt ?? this.lastDataSeenAt,
      workoutWriteGranted: clearWorkoutWriteGranted
          ? null
          : (workoutWriteGranted ?? this.workoutWriteGranted),
      message: clearMessage ? null : (message ?? this.message),
    );
  }
}
