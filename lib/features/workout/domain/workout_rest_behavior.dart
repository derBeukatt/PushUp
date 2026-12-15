/// How the workout timer behaves while the rest timer is running.
enum WorkoutRestBehavior {
  /// Default: the workout timer keeps running while resting.
  keepRunning,

  /// The workout timer pauses while resting and resumes afterwards.
  pause,
}
