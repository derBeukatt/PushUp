/// Recognition timing tuned to the digit count of the next expected rep.
///
/// Single-digit numbers (0–9) get a short listen window so the count
/// updates almost immediately. Multi-digit numbers (10+) get a longer
/// window because phrases such as "twenty three" take more time to say.
class VoiceRecognitionTiming {
  const VoiceRecognitionTiming({
    required this.pauseFor,
    required this.listenFor,
  });

  /// Silence duration after speech before the recognizer treats the
  /// utterance as complete.
  final Duration pauseFor;

  /// Maximum total duration of a listen session.
  final Duration listenFor;
}

/// Computes the recognition timing for the next rep to be counted,
/// where [currentRepCount] is the current rep count.
///
/// The next rep number is `[currentRepCount] + 1`. Its digit count
/// drives the timing: one digit gets a fast, tight window; each
/// additional digit adds time so longer numbers are not cut off.
VoiceRecognitionTiming timingForNextRep(int currentRepCount) {
  final nextRep = currentRepCount + 1;
  final digits = nextRep <= 0 ? 1 : nextRep.toString().length;
  final pauseFor = Duration(
    milliseconds: 400 + (digits - 1) * 220,
  );

  // The platform recognizer is unreliable when its maximum listen duration
  // is shortened to the length of a short utterance. Keep a stable, generous
  // maximum session and adapt the post-speech silence timeout instead. This
  // lets 1-digit responses end quickly without cutting off longer numbers.
  const listenFor = Duration(seconds: 45);
  return VoiceRecognitionTiming(pauseFor: pauseFor, listenFor: listenFor);
}
