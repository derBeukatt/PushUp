/// Read-permission state for the health platform.
///
/// iOS never reveals whether read access was granted, so [unknown] and
/// [requested] are expected there. On Android [granted] and [denied] are
/// verified through the platform.
enum HealthReadAccess {
  notRequested,

  /// iOS: the authorization request completed, grant state is opaque.
  requested,

  /// Android: verified. iOS: inferred after data was successfully read.
  granted,
  denied,
  unknown,
}

extension HealthReadAccessState on HealthReadAccess {
  bool get isGranted => this == HealthReadAccess.granted;

  bool get isDenied => this == HealthReadAccess.denied;
}
