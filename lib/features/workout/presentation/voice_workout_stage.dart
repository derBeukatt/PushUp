import 'package:material_ui/material_ui.dart';

import '../domain/rep_detector.dart';
import '../domain/voice_session_state.dart';
import 'workout_providers.dart';

/// Microphone-focused workout overlay used when voice counting is active.
///
/// Reuses the dark workout aesthetic of the camera/manual stages, but replaces
/// the face progress ring and camera preview with a microphone pulse driven by
/// the recognized sound level.
class VoiceWorkoutStage extends StatelessWidget {
  const VoiceWorkoutStage({
    super.key,
    required this.workoutState,
    required this.isResting,
  });

  final RepDetectorState workoutState;

  /// Whether the rest timer is running or paused.
  final bool isResting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final voice = workoutState.voice;
    final accent = colors.primary;
    final phaseLabel = _phaseLabel(voice);
    final caption = _caption(voice);
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final level = disableAnimations
        ? 0.0
        : voice.soundLevel.clamp(0.0, 1.0).toDouble();
    final justCounted =
        workoutState.status == DetectorStatus.counting &&
        workoutState.result.repJustCounted;

    return Semantics(
      label:
          'Voice counting. $phaseLabel. ${workoutState.repCount} reps. '
          '$caption',
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF0E131A),
              Color.lerp(const Color(0xFF0E131A), accent, 0.16)!,
              const Color(0xFF0E131A),
            ],
            stops: const [0.0, 0.55, 1.0],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _GlowRing(
                    size: 330,
                    color: Colors.white.withValues(alpha: 0.05),
                  ),
                  _GlowRing(
                    size: 270,
                    color: accent.withValues(alpha: 0.14),
                  ),
                  _GlowRing(
                    size: 220,
                    color: Colors.white.withValues(alpha: 0.06),
                  ),
                ],
              ),
            ),
            if (voice.localeLabel != null)
              Positioned(
                top: 14,
                left: 14,
                child: _LanguageChip(label: voice.localeLabel!),
              ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Pulse ring driven by the microphone level. It is
                      // static when the user disabled animations.
                      Stack(
                        alignment: Alignment.center,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            curve: Curves.easeOut,
                            width: 196 + level * 52,
                            height: 196 + level * 52,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: accent.withValues(
                                  alpha: 0.18 + level * 0.42,
                                ),
                                width: 2,
                              ),
                            ),
                          ),
                          AnimatedScale(
                            scale: justCounted ? 1.08 : 1.0,
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutBack,
                            child: Container(
                              width: 196,
                              height: 196,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF151C26),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.65),
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: accent.withValues(alpha: 0.28),
                                    blurRadius: 44,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    child: Text(
                                      phaseLabel,
                                      key: ValueKey(phaseLabel),
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: accent,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 2.4,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    transitionBuilder: (child, animation) =>
                                        ScaleTransition(
                                          scale: animation,
                                          child: FadeTransition(
                                            opacity: animation,
                                            child: child,
                                          ),
                                        ),
                                    child: Text(
                                      '${workoutState.repCount}',
                                      key: ValueKey(workoutState.repCount),
                                      style: theme.textTheme.displayLarge
                                          ?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: -2,
                                            height: 1.05,
                                          ),
                                    ),
                                  ),
                                  Text(
                                    'reps',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _HeardChip(voice: voice),
                      const SizedBox(height: 10),
                      Text(
                        caption,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white60,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _phaseLabel(VoiceSessionState voice) {
    if (workoutState.isPaused) return 'PAUSED';
    if (voice.isUnavailable) return 'MIC OFF';
    if (isResting) return 'RESTING';
    return switch (voice.status) {
      VoiceSessionStatus.idle ||
      VoiceSessionStatus.initializing => 'STARTING',
      VoiceSessionStatus.listening ||
      VoiceSessionStatus.restarting => 'LISTENING',
      VoiceSessionStatus.paused => 'PAUSED',
      VoiceSessionStatus.permissionDenied ||
      VoiceSessionStatus.unavailable ||
      VoiceSessionStatus.error => 'MIC OFF',
    };
  }

  String _caption(VoiceSessionState voice) {
    if (workoutState.isPaused) return 'Session paused. Resume to keep counting.';
    if (isResting) return 'Mic paused during rest.';
    if (voice.status == VoiceSessionStatus.permissionDenied) {
      return 'Microphone permission denied — enable it in Settings, or use +1.';
    }
    if (voice.isUnavailable) {
      return "Speech recognition isn't available — use +1.";
    }
    if (voice.status == VoiceSessionStatus.initializing ||
        voice.status == VoiceSessionStatus.idle) {
      return 'Starting microphone…';
    }
    return 'Count your reps out loud — say one, two, three…';
  }
}

class _HeardChip extends StatelessWidget {
  const _HeardChip({required this.voice});

  final VoiceSessionState voice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final transcript = voice.lastTranscript;
    if (transcript.isEmpty) {
      return const SizedBox(height: 28);
    }
    final number = voice.lastSpokenNumber;
    return Container(
      constraints: const BoxConstraints(maxWidth: 280),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.hearing_rounded,
            size: 15,
            color: Colors.white70,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              number == null
                  ? 'Heard: “$transcript”'
                  : 'Heard: “$transcript” → $number',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LanguageChip extends StatelessWidget {
  const _LanguageChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 190),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mic_none_rounded, size: 15, color: Colors.white70),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GlowRing extends StatelessWidget {
  const _GlowRing({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
    );
  }
}
