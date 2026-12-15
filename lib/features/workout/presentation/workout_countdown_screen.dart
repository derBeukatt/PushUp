import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'workout_providers.dart';

/// Pre-workout countdown shown after tapping Start workout.
///
/// Counts down 3, 2, 1 and then replaces itself with the active workout
/// screen (where 0 would appear). Session setup/calibration starts when the
/// countdown reaches 1 so detection has a one-second head start before the
/// workout view appears.
class WorkoutCountdownScreen extends ConsumerStatefulWidget {
  const WorkoutCountdownScreen({super.key});

  @override
  ConsumerState<WorkoutCountdownScreen> createState() =>
      _WorkoutCountdownScreenState();
}

class _WorkoutCountdownScreenState
    extends ConsumerState<WorkoutCountdownScreen> {
  static const _startSeconds = 3;

  int _remaining = _startSeconds;
  Timer? _timer;
  Future<void>? _earlyStart;
  bool _navigating = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), _onTick);
  }

  void _onTick(Timer timer) {
    if (!mounted) return;
    if (_remaining > 1) {
      setState(() => _remaining -= 1);
      if (_remaining == 1) {
        _earlyStart = _beginCalibration();
      }
      return;
    }
    // At the end of the 1 second the workout view takes over, where the
    // countdown would otherwise display 0.
    timer.cancel();
    unawaited(_openWorkout());
  }

  Future<void> _beginCalibration() async {
    try {
      await ref.read(repDetectorProvider.notifier).startSession();
    } catch (_) {
      // The workout screen can retry startup if preparation failed.
    }
  }

  Future<void> _openWorkout() async {
    if (_navigating || _cancelling || !mounted) return;
    _navigating = true;
    final earlyStart = _earlyStart;
    if (earlyStart != null) {
      await earlyStart;
    }
    if (!mounted || _cancelling) return;
    context.pushReplacement('/workout');
  }

  Future<void> _cancel() async {
    if (_cancelling || _navigating) return;
    _cancelling = true;
    _timer?.cancel();
    _timer = null;
    final earlyStart = _earlyStart;
    if (earlyStart != null) {
      await earlyStart;
    }
    if (!mounted) return;
    await ref.read(repDetectorProvider.notifier).stopSession();
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_cancel());
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0E13),
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'Cancel countdown',
            onPressed: () => unawaited(_cancel()),
          ),
        ),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const _CountdownBackdrop(),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.42),
                        ),
                      ),
                      child: Text(
                        'GET READY',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.8,
                        ),
                      ),
                    ),
                    const Spacer(),
                    _CountdownDial(remaining: _remaining),
                    const SizedBox(height: 28),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      child: Text(
                        _remaining == 1 ? 'Let\'s go' : 'Get into position',
                        key: ValueKey(_remaining == 1),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _remaining == 1
                          ? 'Starting your workout…'
                          : 'Get into your push-up start position.',
                      key: ValueKey('hint-$_remaining'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: Colors.white.withValues(alpha: 0.66),
                        height: 1.4,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 26),
                    _CountdownProgress(remaining: _remaining),
                    const Spacer(),
                    const _PositionHintCard(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountdownBackdrop extends StatelessWidget {
  const _CountdownBackdrop();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xFF090C11),
                Color.lerp(const Color(0xFF0E131A), colors.primary, 0.16)!,
                const Color(0xFF090C11),
              ],
              stops: const [0.0, 0.55, 1.0],
            ),
          ),
        ),
        Positioned(
          top: -120,
          right: -100,
          child: _GlowOrb(
            size: 300,
            color: colors.primary.withValues(alpha: 0.24),
          ),
        ),
        Positioned(
          bottom: -140,
          left: -110,
          child: _GlowOrb(
            size: 320,
            color: colors.tertiary.withValues(alpha: 0.18),
          ),
        ),
      ],
    );
  }
}

class _GlowOrb extends StatelessWidget {
  const _GlowOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          boxShadow: [
            BoxShadow(color: color, blurRadius: 110, spreadRadius: 30),
          ],
        ),
      ),
    );
  }
}

class _CountdownDial extends StatelessWidget {
  const _CountdownDial({required this.remaining});

  final int remaining;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = remaining == 1 ? colors.tertiary : colors.primary;

    return SizedBox(
      width: 248,
      height: 248,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(remaining),
              tween: Tween(begin: 1.0, end: 0.0),
              duration: const Duration(seconds: 1),
              curve: Curves.linear,
              builder: (context, value, _) {
                return CircularProgressIndicator(
                  value: value,
                  strokeWidth: 7,
                  strokeCap: StrokeCap.round,
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                  valueColor: AlwaysStoppedAnimation<Color>(accent),
                );
              },
            ),
          ),
          Container(
            width: 204,
            height: 204,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF151C26),
              border: Border.all(
                color: accent.withValues(alpha: 0.62),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.30),
                  blurRadius: 54,
                  spreadRadius: 4,
                ),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            transitionBuilder: (child, animation) {
              return ScaleTransition(
                scale: Tween(begin: 0.72, end: 1.0).animate(
                  CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                ),
                child: FadeTransition(opacity: animation, child: child),
              );
            },
            child: Text(
              '$remaining',
              key: ValueKey(remaining),
              style: theme.textTheme.displayLarge?.copyWith(
                color: Colors.white,
                fontSize: 112,
                fontWeight: FontWeight.w900,
                height: 1,
                letterSpacing: -4,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CountdownProgress extends StatelessWidget {
  const _CountdownProgress({required this.remaining});

  final int remaining;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final activeIndex = _WorkoutCountdownScreenState._startSeconds - remaining;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < _WorkoutCountdownScreenState._startSeconds; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: i == activeIndex ? 30 : 8,
              height: 8,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(99),
                color: i <= activeIndex
                    ? colors.primary
                    : Colors.white.withValues(alpha: 0.18),
              ),
            ),
          ),
      ],
    );
  }
}

class _PositionHintCard extends StatelessWidget {
  const _PositionHintCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              Icons.center_focus_strong_rounded,
              color: colors.primary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Push-up start position',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Prop up your phone, hold the top of a push-up, and keep '
                  'your face centered in the camera.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.62),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
