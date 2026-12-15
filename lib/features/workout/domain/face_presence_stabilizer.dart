/// Stabilizes raw per-frame face presence into an anti-flicker signal.
///
/// Detection can drop a face for a frame or two because of motion blur, quick
/// head movement or changing light. Feeding those raw drops straight to the UI
/// and rep detector makes the screen jump between "live camera" and the workout
/// overlay and interrupts a rep that is mid-way through.
///
/// This filter adds hysteresis:
/// * a face must be seen continuously for [enterDelay] before it is "present";
/// * a present face must be missing continuously for [exitDelay] before it is
///   "gone".
class FacePresenceStabilizer {
  FacePresenceStabilizer({
    this.enterDelay = const Duration(milliseconds: 200),
    this.exitDelay = const Duration(milliseconds: 450),
  });

  /// How long a face must be detected before becoming present.
  final Duration enterDelay;

  /// How long a face may be missing before being treated as gone.
  ///
  /// Kept long enough to ride out brief single-frame detection dropouts, but
  /// short enough that stepping out of frame returns to the live camera
  /// quickly.
  final Duration exitDelay;

  bool _present = false;
  DateTime? _presentSince;
  DateTime? _missingSince;

  /// The stabilized face-presence state.
  bool get isPresent => _present;

  /// Feed one raw detection result and get the stabilized presence.
  bool update({required bool hasFace, required DateTime now}) {
    if (_present) {
      if (hasFace) {
        _missingSince = null;
        return true;
      }

      final missingSince = _missingSince ?? now;
      _missingSince = missingSince;
      if (now.difference(missingSince) >= exitDelay) {
        _present = false;
        _missingSince = null;
        _presentSince = null;
        return false;
      }
      return true;
    }

    if (!hasFace) {
      _presentSince = null;
      return false;
    }

    final presentSince = _presentSince ?? now;
    _presentSince = presentSince;
    if (now.difference(presentSince) >= enterDelay) {
      _present = true;
      _presentSince = null;
      _missingSince = null;
      return true;
    }
    return false;
  }

  /// Forget any pending timers and return to "no face".
  void reset() {
    _present = false;
    _presentSince = null;
    _missingSince = null;
  }
}
