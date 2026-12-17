/// Whether the health platform can be used on this device.
enum HealthAvailability {
  available,

  /// Android 9–13: Health Connect is not installed yet.
  needsInstall,

  /// Android: Health Connect needs an update before use.
  needsUpdate,

  /// The OS version is below the supported minimum.
  unsupportedOs,

  /// Work profile, private space, or no Health Connect support.
  unsupportedDevice,

  /// Plugin/platform error.
  unavailable,
}

extension HealthAvailabilityState on HealthAvailability {
  bool get isAvailable => this == HealthAvailability.available;

  bool get needsSetup =>
      this == HealthAvailability.needsInstall ||
      this == HealthAvailability.needsUpdate;

  /// Whether the integration should be hidden entirely.
  bool get isUnsupported =>
      this == HealthAvailability.unsupportedOs ||
      this == HealthAvailability.unsupportedDevice;
}
