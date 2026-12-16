/// Why a spoken number did not change the rep count.
enum VoiceCountRejection {
  /// The spoken number is equal to or lower than the current count. This
  /// usually means a duplicate partial result or ambient speech.
  lowerOrEqual,

  /// The number is negative or above the configured maximum.
  tooLarge,

  /// Optional time-based debounce guard.
  debounce,
}

/// Result of feeding one spoken number to a [VoiceRepCounter].
class VoiceCountUpdate {
  const VoiceCountUpdate({
    required this.accepted,
    required this.spoken,
    required this.count,
    this.rejection,
  });

  /// Whether the counter moved to the [spoken] value.
  final bool accepted;

  /// The number that was recognized.
  final int spoken;

  /// The counter value after this update (unchanged when rejected).
  final int count;

  /// Why the update was rejected, or `null` when accepted.
  final VoiceCountRejection? rejection;
}

/// Monotonic rep counter for voice counting.
///
/// The user says an absolute number ("twenty three"), so a spoken value only
/// moves the count forward. Cumulative partial results such as "twenty" then
/// "twenty three" therefore count once, and a missed number self-heals when
/// the next number is spoken.
class VoiceRepCounter {
  VoiceRepCounter({this.maxCount = 10000});

  /// Upper bound accepted from speech. Must match the detector counter clamp.
  final int maxCount;

  int _count = 0;
  int? _lastSpoken;

  int get count => _count;

  /// The last accepted spoken value.
  int? get lastSpoken => _lastSpoken;

  /// Applies one spoken number.
  ///
  /// [now] is accepted for a future time-based debounce; the monotonic rule
  /// already deduplicates cumulative partial transcripts.
  VoiceCountUpdate accept({required int spoken, required DateTime now}) {
    if (spoken < 0 || spoken > maxCount) {
      return VoiceCountUpdate(
        accepted: false,
        spoken: spoken,
        count: _count,
        rejection: VoiceCountRejection.tooLarge,
      );
    }
    if (spoken <= _count) {
      return VoiceCountUpdate(
        accepted: false,
        spoken: spoken,
        count: _count,
        rejection: VoiceCountRejection.lowerOrEqual,
      );
    }
    _count = spoken;
    _lastSpoken = spoken;
    return VoiceCountUpdate(accepted: true, spoken: spoken, count: _count);
  }

  /// Keeps the counter in sync after a manual `+1` / `-1` correction.
  void setCount(int value) {
    _count = value.clamp(0, maxCount);
  }

  /// Resets the counter for a new session.
  void reset() {
    _count = 0;
    _lastSpoken = null;
  }
}
