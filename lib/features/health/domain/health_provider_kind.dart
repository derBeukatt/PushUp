/// The health platform backing the integration.
enum HealthProviderKind {
  appleHealth,
  healthConnect,

  /// A platform where health data is not available (web/desktop).
  unsupported,
}

extension HealthProviderKindLabels on HealthProviderKind {
  String get label => switch (this) {
    HealthProviderKind.appleHealth => 'Apple Health',
    HealthProviderKind.healthConnect => 'Health Connect',
    HealthProviderKind.unsupported => 'Health',
  };

  String get shortLabel => switch (this) {
    HealthProviderKind.appleHealth => 'Apple Health',
    HealthProviderKind.healthConnect => 'Health Connect',
    HealthProviderKind.unsupported => 'Health',
  };

  String get readDescription => switch (this) {
    HealthProviderKind.appleHealth => 'Read heart rate from Apple Health',
    HealthProviderKind.healthConnect => 'Read heart rate from Health Connect',
    HealthProviderKind.unsupported => 'Read heart rate',
  };

  String get openSettingsLabel => switch (this) {
    HealthProviderKind.appleHealth => 'Open Health app',
    HealthProviderKind.healthConnect => 'Open Health Connect',
    HealthProviderKind.unsupported => 'Open settings',
  };

  String get writeToggleLabel => switch (this) {
    HealthProviderKind.appleHealth => 'Save workouts to Apple Health',
    HealthProviderKind.healthConnect => 'Save workouts to Health Connect',
    HealthProviderKind.unsupported => 'Save workouts',
  };
}
