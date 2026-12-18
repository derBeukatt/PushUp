import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/workout_session_record.dart';
import '../../health/data/heart_rate_sync_controller.dart';
import '../../health/domain/heart_rate_sync_status.dart';
import '../../health/presentation/health_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/rep_counting_mode.dart';
import '../domain/rep_detector.dart';
import '../domain/voice_session_state.dart';
import 'voice_workout_stage.dart';
import 'workout_providers.dart';

/// Active workout session screen.
///
/// Displays the camera preview, runs on-device face detection, counts
/// repetitions, and exposes the rest timer and manual correction controls.
class WorkoutScreen extends ConsumerStatefulWidget {
  const WorkoutScreen({super.key});

  @override
  ConsumerState<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends ConsumerState<WorkoutScreen>
    with WidgetsBindingObserver {
  bool _cameraInitError = false;
  bool _pausedForLifecycle = false;
  late final RepDetectorNotifier _repDetectorNotifier;
  Timer? _elapsedTicker;
  int? _lastElapsedSecond;

  @override
  void initState() {
    super.initState();
    _repDetectorNotifier = ref.read(repDetectorProvider.notifier);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(repDetectorProvider);
      if (!state.isSessionActive) {
        _repDetectorNotifier.startSession();
      }
    });
    // Manual mode gets no camera frames to trigger rebuilds. Poll at a
    // sub-second cadence and rebuild only when the displayed second changes,
    // so the timer ticks promptly instead of waiting for the next 1s phase.
    _elapsedTicker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      final state = ref.read(repDetectorProvider);
      if (!state.isSessionActive) return;
      final elapsedSecond = state.workoutTimer
          .elapsedAt(DateTime.now())
          .inSeconds;
      if (elapsedSecond == _lastElapsedSecond) return;
      _lastElapsedSecond = elapsedSecond;
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final notifier = ref.read(repDetectorProvider.notifier);
    final current = ref.read(repDetectorProvider);
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (current.isSessionActive && !current.isPaused) {
        notifier.setLifecyclePaused(true);
        _pausedForLifecycle = true;
      }
      return;
    }
    if (state == AppLifecycleState.resumed && _pausedForLifecycle) {
      notifier.setLifecyclePaused(false);
      _pausedForLifecycle = false;
    }
  }

  @override
  void dispose() {
    _elapsedTicker?.cancel();
    _elapsedTicker = null;
    WidgetsBinding.instance.removeObserver(this);
    _repDetectorNotifier.stopSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workoutState = ref.watch(repDetectorProvider);
    final restTimer = ref.watch(restTimerProvider);
    final mode = workoutState.countingMode;
    final isVoiceMode = mode == RepCountingMode.voice;
    final usesCamera = mode.usesCamera;
    final isResting = restTimer.timer.isRunning || restTimer.timer.isPaused;
    final elapsed = workoutState.workoutTimer.elapsedAt(DateTime.now());

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workout'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Leave workout (discard)',
          onPressed: () async {
            await ref.read(repDetectorProvider.notifier).stopSession();
            if (context.mounted) Navigator.of(context).pop();
          },
        ),
        actions: [
          if (mode == RepCountingMode.auto)
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: 'Recalibrate',
              onPressed: () =>
                  ref.read(repDetectorProvider.notifier).recalibrate(),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Live camera while no face is visible; opaque workout graphic
            // (with the rep counter) fades in once a face is confirmed. In
            // manual mode the graphic is always shown and the camera stays off.
            Expanded(
              flex: 3,
              child: isVoiceMode
                  ? VoiceWorkoutStage(
                      workoutState: workoutState,
                      isResting: isResting,
                    )
                  : _WorkoutStage(
                      controller: usesCamera
                          ? ref.read(cameraServiceProvider).controller
                          : null,
                      isInitialized:
                          usesCamera &&
                          ref.read(cameraServiceProvider).isInitialized,
                      faceVisible: workoutState.faceVisible,
                      workoutState: workoutState,
                      elapsed: elapsed,
                    ),
            ),
            if (isVoiceMode &&
                (workoutState.voice.isUnavailable ||
                    workoutState.voice.errorMessage != null)) ...[
              const SizedBox(height: 8),
              _VoiceStatusBar(
                message:
                    workoutState.voice.errorMessage ??
                    'Speech recognition is unavailable. Use +1 to count.',
                onRetry:
                    workoutState.voice.status ==
                        VoiceSessionStatus.permissionDenied
                    ? null
                    : () => ref.read(repDetectorProvider.notifier).retryVoice(),
              ),
            ] else if (usesCamera &&
                (_cameraInitError || workoutState.error != null)) ...[
              const SizedBox(height: 8),
              _CameraErrorBar(
                message:
                    workoutState.error ??
                    'Camera unavailable on this device. Rep counting UI is '
                        'shown without a live preview.',
                onRetry: () {
                  setState(() => _cameraInitError = false);
                  ref.read(repDetectorProvider.notifier).startSession();
                },
              ),
            ],
            // Calibration / detection hint.
            const SizedBox(height: 10),
            _DetectionHint(workoutState: workoutState),
            // Rest timer overlay (shown when running, paused, or finished).
            if (restTimer.timer.isRunning ||
                restTimer.timer.isPaused ||
                restTimer.expired) ...[
              const SizedBox(height: 10),
              _RestTimerPanel(
                remaining: restTimer.expired
                    ? Duration.zero
                    : restTimer.timer.remainingAt(DateTime.now()),
                isRunning: restTimer.timer.isRunning,
                isPaused: restTimer.timer.isPaused,
                expired: restTimer.expired,
                duration: restTimer.timer.duration,
                onCancel: () => ref.read(restTimerProvider.notifier).cancel(),
                onAdd: () =>
                    ref.read(restTimerProvider.notifier).adjustSeconds(15),
                onRemove: () =>
                    ref.read(restTimerProvider.notifier).adjustSeconds(-15),
              ),
            ],
            const SizedBox(height: 12),
            // Primary controls.
            _WorkoutControls(
              isActive: workoutState.isSessionActive,
              isPaused: workoutState.isPaused,
              onStart: () =>
                  ref.read(repDetectorProvider.notifier).startSession(),
              onPauseResume: () => ref
                  .read(repDetectorProvider.notifier)
                  .setPaused(!workoutState.isPaused),
              onFinish: () async {
                final saved = await ref
                    .read(repDetectorProvider.notifier)
                    .finishAndSave();
                if (!context.mounted) return;
                final messenger = ScaffoldMessenger.of(context);
                if (saved == null) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Workout discarded (no reps).'),
                    ),
                  );
                  Navigator.of(context).pop();
                  return;
                }

                final shouldFetch =
                    ref.read(healthEnabledProvider) &&
                    ref.read(healthReadHeartRateProvider);
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(
                      shouldFetch
                          ? 'Workout saved. Fetching heart rate…'
                          : 'Workout saved.',
                    ),
                  ),
                );

                if (shouldFetch) {
                  // Never block completion/navigation on health work.
                  final controller = ref.read(heartRateSyncControllerProvider);
                  unawaited(
                    _showHeartRateOutcome(controller, saved, messenger),
                  );
                }
                if (ref.read(healthEnabledProvider) &&
                    ref.read(healthWriteWorkoutsProvider)) {
                  unawaited(
                    ref.read(workoutExportControllerProvider).enqueue(saved),
                  );
                }
                Navigator.of(context).pop();
              },
              onAddRep: () =>
                  ref.read(repDetectorProvider.notifier).adjustReps(1),
              onRemoveRep: () =>
                  ref.read(repDetectorProvider.notifier).adjustReps(-1),
              onStartRest: () => ref.read(restTimerProvider.notifier).start(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showHeartRateOutcome(
    HeartRateSyncController controller,
    SavedWorkoutSession saved,
    ScaffoldMessengerState messenger,
  ) async {
    String message;
    try {
      final outcome = await controller.enqueue(saved);
      final average = outcome?.averageBpm;
      switch (outcome?.status) {
        case HeartRateSyncStatus.complete when average != null:
          message = 'Workout saved · Avg HR $average bpm';
        case HeartRateSyncStatus.noData:
          message = 'Workout saved. No heart rate found for this workout.';
        case HeartRateSyncStatus.complete:
          message = 'Workout saved.';
        case HeartRateSyncStatus.skipped:
        case null:
          message = 'Workout saved.';
        case HeartRateSyncStatus.permissionDenied:
        case HeartRateSyncStatus.unavailable:
        case HeartRateSyncStatus.failed:
        case HeartRateSyncStatus.pending:
        case HeartRateSyncStatus.fetching:
          message = 'Workout saved. Heart rate unavailable.';
      }
    } catch (_) {
      message = 'Workout saved. Heart rate unavailable.';
    }
    if (!messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

class _WorkoutStage extends StatelessWidget {
  const _WorkoutStage({
    required this.controller,
    required this.isInitialized,
    required this.faceVisible,
    required this.workoutState,
    required this.elapsed,
  });

  final CameraController? controller;
  final bool isInitialized;
  final bool faceVisible;
  final RepDetectorState workoutState;
  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    final ready = controller != null && isInitialized;
    final isManualMode = workoutState.countingMode == RepCountingMode.manual;

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (isManualMode)
            _WorkoutGraphicOverlay(workoutState: workoutState, isManual: true)
          else ...[
            // Camera layer: only revealed while no face is detected.
            _CameraPreviewLayer(
              controller: controller,
              isInitialized: isInitialized,
              workoutState: workoutState,
            ),
            if (ready)
              IgnorePointer(
                ignoring: faceVisible,
                child: ExcludeSemantics(
                  excluding: faceVisible,
                  child: AnimatedOpacity(
                    opacity: faceVisible ? 1 : 0,
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    child: AnimatedScale(
                      scale: faceVisible ? 1 : 0.94,
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
                      child: _WorkoutGraphicOverlay(workoutState: workoutState),
                    ),
                  ),
                ),
              ),
          ],
          // Session timer stays visible over both the camera and the overlay.
          Positioned(
            top: 14,
            right: 14,
            child: _SessionTimerPill(elapsed: elapsed),
          ),
        ],
      ),
    );
  }
}

class _SessionTimerPill extends StatelessWidget {
  const _SessionTimerPill({required this.elapsed});

  final Duration elapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final totalSeconds = elapsed.inSeconds;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    final timeText =
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: colors.primary.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timer_outlined, size: 16, color: colors.primary),
          const SizedBox(width: 6),
          // Tabular digits plus a fixed width keep the pill from resizing as
          // the elapsed time changes (e.g. narrower "1" digits in 00:11).
          SizedBox(
            width: 56,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: Text(
                timeText,
                maxLines: 1,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraPreviewLayer extends StatelessWidget {
  const _CameraPreviewLayer({
    required this.controller,
    required this.isInitialized,
    required this.workoutState,
  });

  final CameraController? controller;
  final bool isInitialized;
  final RepDetectorState workoutState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (controller == null || !isInitialized) {
      return Container(
        color: colors.surfaceContainerHighest,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.videocam_off_rounded,
                size: 52,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(height: 12),
              Text(
                'Initializing camera…',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final previewSize = controller!.value.previewSize;
    final hint = switch (workoutState.status) {
      DetectorStatus.noFace => 'No face detected — move into frame',
      DetectorStatus.paused => 'Paused — resume to continue',
      DetectorStatus.calibrating => 'Finding your face…',
      DetectorStatus.counting => 'Keep moving into frame',
    };

    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (previewSize != null)
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  // previewSize is reported in landscape sensor dimensions;
                  // swap for portrait display so the preview fills the frame.
                  width: previewSize.height,
                  height: previewSize.width,
                  child: CameraPreview(controller!),
                ),
              ),
            )
          else
            Center(child: CameraPreview(controller!)),
          const IgnorePointer(
            child: CustomPaint(
              painter: _CornerBracketsPainter(
                color: Colors.white70,
                inset: 22,
                length: 30,
                strokeWidth: 3,
              ),
            ),
          ),
          // Gradient scrim keeps the hint readable over any camera image.
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.center,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                ),
              ),
            ),
          ),
          Positioned(
            top: 14,
            left: 14,
            child: _RepCountPill(count: workoutState.repCount),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 18,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.center_focus_strong_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        hint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RepCountPill extends StatelessWidget {
  const _RepCountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        '$count reps',
        style: theme.textTheme.labelMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _WorkoutGraphicOverlay extends StatelessWidget {
  const _WorkoutGraphicOverlay({
    required this.workoutState,
    this.isManual = false,
  });

  final RepDetectorState workoutState;
  final bool isManual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = colors.primary;
    final counting = workoutState.status == DetectorStatus.counting;
    final justCounted = counting && workoutState.result.repJustCounted;

    final phaseLabel = isManual
        ? (workoutState.status == DetectorStatus.paused ? 'PAUSED' : 'MANUAL')
        : switch (workoutState.status) {
            DetectorStatus.counting =>
              workoutState.phase == RepPhase.down ? 'DOWN' : 'UP',
            DetectorStatus.calibrating => 'CALIBRATING',
            DetectorStatus.paused => 'PAUSED',
            DetectorStatus.noFace => 'GET READY',
          };

    final caption = isManual
        ? (workoutState.status == DetectorStatus.paused
              ? 'Session paused'
              : 'Manual counting — tap +1 rep after each push-up')
        : switch (workoutState.status) {
            DetectorStatus.counting => 'Face detected — keep going',
            DetectorStatus.calibrating => 'Hold the top position to calibrate',
            DetectorStatus.paused => 'Session paused',
            DetectorStatus.noFace => 'Move into frame',
          };

    final progress = counting
        ? workoutState.result.progressTowardDown.clamp(0.0, 1.0)
        : 0.0;

    return DecoratedBox(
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
          // Concentric glow rings give the overlay a focused workout feel.
          Center(
            child: Stack(
              alignment: Alignment.center,
              children: [
                _GlowRing(
                  size: 330,
                  color: Colors.white.withValues(alpha: 0.05),
                ),
                _GlowRing(size: 270, color: accent.withValues(alpha: 0.14)),
                _GlowRing(
                  size: 220,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ],
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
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
                                style: theme.textTheme.labelSmall?.copyWith(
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
                                style: theme.textTheme.displayLarge?.copyWith(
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
                    if (!isManual) ...[
                      const SizedBox(height: 22),
                      SizedBox(
                        width: 220,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.12,
                            ),
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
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

class _CornerBracketsPainter extends CustomPainter {
  const _CornerBracketsPainter({
    required this.color,
    required this.inset,
    required this.length,
    required this.strokeWidth,
  });

  final Color color;
  final double inset;
  final double length;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final left = inset;
    final top = inset;
    final right = size.width - inset;
    final bottom = size.height - inset;
    if (right <= left || bottom <= top) return;

    final path = Path()
      // Top-left
      ..moveTo(left, top + length)
      ..lineTo(left, top)
      ..lineTo(left + length, top)
      // Top-right
      ..moveTo(right - length, top)
      ..lineTo(right, top)
      ..lineTo(right, top + length)
      // Bottom-right
      ..moveTo(right, bottom - length)
      ..lineTo(right, bottom)
      ..lineTo(right - length, bottom)
      // Bottom-left
      ..moveTo(left + length, bottom)
      ..lineTo(left, bottom)
      ..lineTo(left, bottom - length);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CornerBracketsPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.inset != inset ||
        oldDelegate.length != length ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}

class _CameraErrorBar extends StatelessWidget {
  const _CameraErrorBar({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _VoiceStatusBar extends StatelessWidget {
  const _VoiceStatusBar({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: colors.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Icon(Icons.mic_off_rounded, color: colors.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onErrorContainer,
                ),
              ),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}

class _DetectionHint extends StatelessWidget {
  const _DetectionHint({required this.workoutState});

  final RepDetectorState workoutState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    String hint;
    if (workoutState.countingMode == RepCountingMode.manual) {
      hint = workoutState.status == DetectorStatus.paused
          ? 'Session paused. Tap resume to keep counting.'
          : 'Manual mode is active. Tap +1 rep after each push-up.';
    } else if (workoutState.countingMode == RepCountingMode.voice) {
      if (workoutState.isPaused) {
        hint = 'Session paused. Tap resume to keep counting.';
      } else if (workoutState.voice.status ==
          VoiceSessionStatus.permissionDenied) {
        hint =
            'Microphone permission denied — enable it in Settings, '
            'or use +1 to count manually.';
      } else if (workoutState.voice.isUnavailable) {
        hint = 'Speech recognition is unavailable. Use +1 to count manually.';
      } else {
        hint =
            'Voice mode is active. Count out loud; the mic sets the counter.';
      }
    } else if (workoutState.status == DetectorStatus.calibrating) {
      hint = 'Position your phone facing your plank. Hold still to calibrate.';
    } else if (workoutState.status == DetectorStatus.noFace) {
      hint = 'Face not visible — adjust angle or lighting.';
    } else if (workoutState.status == DetectorStatus.paused) {
      hint = 'Session paused. Tap resume to keep counting.';
    } else {
      final baseline = workoutState.baseline;
      hint = baseline == null
          ? 'Calibrating…'
          : 'Baseline set. Lower your chest to count a rep.';
    }

    return Text(
      hint,
      style: theme.textTheme.bodySmall?.copyWith(
        color: colors.onSurfaceVariant,
        height: 1.4,
      ),
      textAlign: TextAlign.center,
    );
  }
}

class _RestTimerPanel extends StatelessWidget {
  const _RestTimerPanel({
    required this.remaining,
    required this.isRunning,
    required this.isPaused,
    required this.expired,
    required this.duration,
    required this.onCancel,
    required this.onAdd,
    required this.onRemove,
  });

  final Duration remaining;
  final bool isRunning;
  final bool isPaused;
  final bool expired;
  final Duration duration;
  final VoidCallback onCancel;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final minutes = remaining.inMinutes.remainder(60);
    final seconds = remaining.inSeconds.remainder(60);
    final timeText =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    final foreground = expired
        ? colors.onErrorContainer
        : colors.onPrimaryContainer;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: expired ? colors.errorContainer : colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          children: [
            Row(
              children: [
                Icon(
                  expired
                      ? Icons.timer_off_rounded
                      : isPaused
                      ? Icons.pause_circle_outline_rounded
                      : Icons.timer_rounded,
                  color: foreground,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        expired
                            ? 'Rest timer finished'
                            : isPaused
                            ? 'Rest timer paused'
                            : 'Rest timer',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        timeText,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: foreground,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (isRunning || isPaused)
              Row(
                children: [
                  Expanded(
                    child: _RestTimerButton(
                      icon: Icons.remove_rounded,
                      label: '-15s',
                      onPressed: onRemove,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _RestTimerButton(
                      icon: Icons.add_rounded,
                      label: '+15s',
                      onPressed: onAdd,
                      color: foreground,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _RestTimerButton(
                      icon: Icons.cancel_rounded,
                      label: 'Cancel',
                      onPressed: onCancel,
                      color: foreground,
                    ),
                  ),
                ],
              )
            else
              SizedBox(
                width: double.infinity,
                child: _RestTimerButton(
                  icon: Icons.cancel_rounded,
                  label: 'Cancel',
                  onPressed: onCancel,
                  color: foreground,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RestTimerButton extends StatelessWidget {
  const _RestTimerButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.color,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.15),
        foregroundColor: color,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: Theme.of(context).textTheme.labelSmall,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16),
            const SizedBox(width: 4),
            Text(label, maxLines: 1, softWrap: false),
          ],
        ),
      ),
    );
  }
}

class _WorkoutControls extends StatelessWidget {
  const _WorkoutControls({
    required this.isActive,
    required this.isPaused,
    required this.onStart,
    required this.onPauseResume,
    required this.onFinish,
    required this.onAddRep,
    required this.onRemoveRep,
    required this.onStartRest,
  });

  final bool isActive;
  final bool isPaused;
  final VoidCallback onStart;
  final VoidCallback onPauseResume;
  final VoidCallback onFinish;
  final VoidCallback onAddRep;
  final VoidCallback onRemoveRep;
  final VoidCallback onStartRest;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _ControlButton(
                    icon: isActive
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    label: isActive ? (isPaused ? 'Resume' : 'Pause') : 'Start',
                    onPressed: isActive ? onPauseResume : onStart,
                    primary: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ControlButton(
                    icon: Icons.stop_rounded,
                    label: 'Finish',
                    onPressed: onFinish,
                    primary: false,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _ControlButton(
                    icon: Icons.remove_circle_outline_rounded,
                    label: '-1 rep',
                    onPressed: onRemoveRep,
                    primary: false,
                    compact: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ControlButton(
                    icon: Icons.add_circle_outline_rounded,
                    label: '+1 rep',
                    onPressed: onAddRep,
                    primary: false,
                    compact: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ControlButton(
                    icon: Icons.access_alarm_rounded,
                    label: 'Rest 1:00',
                    onPressed: onStartRest,
                    primary: false,
                    compact: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.primary,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool primary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (primary) {
      return FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }

    if (compact) {
      // Keep compact controls on a single line even on narrow screens or
      // with large text scaling; FittedBox shrinks the row instead of letting
      // the label wrap into multiple lines.
      return OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          side: BorderSide(color: colors.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: theme.textTheme.labelMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 4),
              Text(label, maxLines: 1, softWrap: false),
            ],
          ),
        ),
      );
    }

    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 54),
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
