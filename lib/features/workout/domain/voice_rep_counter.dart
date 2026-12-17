/// Why a spoken number did not change the rep count.
enum VoiceCountRejection {
  /// The spoken number is equal to or lower than the current count. This
  /// usually means a duplicate partial result or ambient speech.
  lowerOrEqual,

  /// The number is negative or above the configured maximum.
  tooLarge,

  /// Optional time-based debounce guard.
  debounce,

  /// The number jumped implausibly far ahead of the current count and did not
  /// look like a sequence of merged spoken numbers. Ignoring it keeps one bad
  /// recognition from locking the counter far ahead of the real rep count.
  implausibleJump,
}

/// Result of feeding one spoken number to a [VoiceRepCounter].
class VoiceCountUpdate {
  const VoiceCountUpdate({
    required this.accepted,
    required this.spoken,
    required this.count,
    this.interpreted,
    this.rejection,
  });

  /// Whether the counter moved to the [count] value.
  final bool accepted;

  /// The raw number recognized from speech.
  final int spoken;

  /// The counter value after this update (unchanged when rejected).
  final int count;

  /// When the recognizer concatenated several spoken rep numbers (for example
  /// "2" followed quickly by "3" becoming `23`), the last rep number in that
  /// sequence. `null` when [spoken] was used as-is.
  final int? interpreted;

  /// Why the update was rejected, or `null` when accepted.
  final VoiceCountRejection? rejection;

  /// The value the counter actually considered: [interpreted] when merged
  /// numbers were unpacked, otherwise [spoken].
  int get effectiveSpoken => interpreted ?? spoken;

  /// Whether [spoken] was unpacked from a merged sequence.
  bool get wasInterpreted => interpreted != null;
}

/// Monotonic rep counter for voice counting.
///
/// The user says an absolute number ("twenty three"), so a spoken value only
/// moves the count forward. Cumulative partial results such as "twenty" then
/// "twenty three" therefore count once, and a missed number self-heals when
/// the next number is spoken.
///
/// Fast counting can make the recognizer concatenate consecutive rep numbers
/// into one token (`"2"` then `"3"` becomes `23`, or `"19"` then `"20"` becomes
/// `1920`). Those sequences are unpacked using the current count as context so
/// the counter advances to the last rep that was actually spoken.
class VoiceRepCounter {
  VoiceRepCounter({this.maxCount = 10000, this.maxPlausibleJump = 10});

  /// Upper bound accepted from speech. Must match the detector counter clamp.
  final int maxCount;

  /// Largest forward jump accepted once counting has started. A single
  /// recognition far beyond this is treated as noise instead of locking the
  /// count in the future.
  final int maxPlausibleJump;

  /// A merged sequence may skip a small number of reps between segments.
  static const _maxMergedGap = 3;

  /// Longest decimal segment considered while unpacking merged numbers.
  static const _maxSegmentDigits = 5;

  int _count = 0;
  int? _lastSpoken;

  int get count => _count;

  /// The last value applied to the counter (the unpacked value when a merged
  /// sequence was recognized).
  int? get lastSpoken => _lastSpoken;

  /// Applies one spoken number.
  ///
  /// [fromDigits] tells the counter whether the last parsed number started with
  /// a digit token, which lets a merged `12` at the start of a session be
  /// treated as reps 1 and 2 while a spoken word such as `twelve` remains the
  /// absolute count 12.
  VoiceCountUpdate accept({
    required int spoken,
    required DateTime now,
    bool fromDigits = false,
  }) {
    if (spoken < 0) {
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

    final interpreted = _interpretMergedSequence(
      spoken,
      fromDigits: fromDigits,
    );
    if (interpreted != null) {
      if (interpreted <= _count) {
        // The whole sequence was already counted; this is a cumulative partial
        // or final result arriving again.
        return VoiceCountUpdate(
          accepted: false,
          spoken: spoken,
          count: _count,
          interpreted: interpreted,
          rejection: VoiceCountRejection.lowerOrEqual,
        );
      }
      _count = interpreted;
      _lastSpoken = interpreted;
      return VoiceCountUpdate(
        accepted: true,
        spoken: spoken,
        count: _count,
        interpreted: interpreted,
      );
    }

    if (spoken > maxCount) {
      return VoiceCountUpdate(
        accepted: false,
        spoken: spoken,
        count: _count,
        rejection: VoiceCountRejection.tooLarge,
      );
    }
    // The first number may be any absolute count so a user can start mid-set.
    // After that, reject wild jumps so one bad result cannot lock the count.
    if (_count > 0 && spoken - _count > maxPlausibleJump) {
      return VoiceCountUpdate(
        accepted: false,
        spoken: spoken,
        count: _count,
        rejection: VoiceCountRejection.implausibleJump,
      );
    }

    _count = spoken;
    _lastSpoken = spoken;
    return VoiceCountUpdate(accepted: true, spoken: spoken, count: _count);
  }

  /// Unpacks [spoken] when its decimal digits look like several consecutive rep
  /// numbers concatenated by the recognizer.
  ///
  /// For example, with count 2 and spoken `23` the digits split into `[2, 3]`
  /// and the last rep number `3` is returned. `1920` at count 18 splits into
  /// `[19, 20]` and returns `20`. Returns `null` when no plausible sequence
  /// ending at or after the current count exists.
  int? _interpretMergedSequence(int spoken, {required bool fromDigits}) {
    // At the very start of a session, only digit output is ambiguous. A word
    // like "twelve" is a deliberate absolute count, while digit `12` is often
    // a fast "one, two" merged by the recognizer.
    if (_count == 0 && !fromDigits) return null;
    final text = spoken.toString();
    if (text.length < 2) return null;
    final digits = [for (final code in text.codeUnits) code - 48];
    return _findMergedSequence(digits, 0, <int>[]);
  }

  int? _findMergedSequence(List<int> digits, int index, List<int> segments) {
    if (index == digits.length) {
      if (segments.length < 2) return null;
      final last = segments.last;
      if (last < _count || last > maxCount) return null;
      return last;
    }
    // Rep numbers are positive and cannot have leading zeros.
    if (digits[index] == 0) return null;

    var value = 0;
    for (var end = index; end < digits.length; end++) {
      final length = end - index + 1;
      if (length > _maxSegmentDigits) break;
      value = value * 10 + digits[end];
      if (value > maxCount) break;
      if (!_isPlausibleSegment(value, segments)) continue;

      segments.add(value);
      final found = _findMergedSequence(digits, end + 1, segments);
      if (found != null) return found;
      segments.removeLast();
    }
    return null;
  }

  bool _isPlausibleSegment(int value, List<int> segments) {
    if (segments.isEmpty) {
      // A cumulative transcript may include already-counted numbers, so the
      // sequence can start at or below the current count, but never beyond the
      // next rep.
      return value >= 1 && value <= _count + 1;
    }
    final previous = segments.last;
    return value > previous && value <= previous + _maxMergedGap;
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
