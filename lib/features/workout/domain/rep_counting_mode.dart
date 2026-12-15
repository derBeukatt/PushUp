/// How repetitions are counted during a workout.
enum RepCountingMode {
  /// Camera + on-device face detection count reps automatically, with manual
  /// correction buttons still available.
  auto,

  /// Camera and detection are disabled; reps are counted only with the manual
  /// controls.
  manual,
}
