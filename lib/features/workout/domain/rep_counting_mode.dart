/// How repetitions are counted during a workout.
enum RepCountingMode {
  /// Camera + on-device face detection count reps automatically, with manual
  /// correction buttons still available.
  auto,

  /// Reps are counted out loud; the microphone and the platform speech
  /// recognizer turn spoken numbers into the rep count.
  voice,

  /// Camera and detection are disabled; reps are counted only with the manual
  /// controls.
  manual;

  /// Whether this mode drives the camera and face-detection pipeline.
  bool get usesCamera => this == RepCountingMode.auto;

  /// Whether this mode listens to the microphone for spoken rep numbers.
  bool get usesMicrophone => this == RepCountingMode.voice;
}
