import 'package:camera/camera.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../data/face_detector_service.dart';
import '../domain/rep_detector.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = ref.read(repDetectorProvider);
      if (!state.isSessionActive) {
        ref.read(repDetectorProvider.notifier).startSession();
      }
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
        notifier.setPaused(true);
        _pausedForLifecycle = true;
      }
      return;
    }
    if (state == AppLifecycleState.resumed && _pausedForLifecycle) {
      // Do not resume if the user started a rest timer while backgrounded.
      if (!ref.read(restTimerProvider).timer.isRunning) {
        notifier.setPaused(false);
      }
      _pausedForLifecycle = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ref.read(repDetectorProvider.notifier).stopSession();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workoutState = ref.watch(repDetectorProvider);
    final restTimer = ref.watch(restTimerProvider);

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
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Recalibrate',
            onPressed: () =>
                ref.read(repDetectorProvider.notifier).recalibrate(),
          ),
          // Debug: Cycle through rotations to test iOS face detection
          IconButton(
            icon: const Icon(Icons.rotate_90_degrees_ccw_rounded),
            tooltip: 'Cycle rotation (debug)',
            onPressed: () {
              const rotations = [
                InputImageRotation.rotation0deg,
                InputImageRotation.rotation90deg,
                InputImageRotation.rotation180deg,
                InputImageRotation.rotation270deg,
              ];
              final current = FaceDetectorServiceImpl.forcedRotation ?? InputImageRotation.rotation0deg;
              final idx = rotations.indexOf(current);
              final next = rotations[(idx + 1) % rotations.length];
              FaceDetectorServiceImpl.forcedRotation = next;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Rotation: $next')),
              );
              // Restart session to apply new rotation
              ref.read(repDetectorProvider.notifier).stopSession();
              Future.delayed(const Duration(milliseconds: 500), () {
                ref.read(repDetectorProvider.notifier).startSession();
              });
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Camera preview + detection overlay.
            Expanded(
              flex: 3,
              child: _CameraView(
                controller: ref.read(cameraServiceProvider).controller,
                isInitialized: ref.read(cameraServiceProvider).isInitialized,
                onCameraError: () {
                  setState(() => _cameraInitError = true);
                },
              ),
            ),
            if (_cameraInitError || workoutState.error != null)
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
            // Session status bar.
            _SessionBar(workoutState: workoutState),
            const SizedBox(height: 10),
            // Big rep counter.
            _RepCounter(
              count: workoutState.repCount,
              phase: workoutState.phase,
              status: workoutState.status,
              justCounted: workoutState.result.repJustCounted,
            ),
            const SizedBox(height: 10),
            // Calibration / detection hint.
            _DetectionHint(workoutState: workoutState),
            const SizedBox(height: 14),
            // Rest timer overlay (shown when running).
            if (restTimer.timer.isRunning || restTimer.expired)
              _RestTimerPanel(
                remaining: restTimer.timer.remainingAt(DateTime.now()),
                isRunning: restTimer.timer.isRunning,
                expired: restTimer.expired,
                duration: restTimer.timer.duration,
                onCancel: () => ref.read(restTimerProvider.notifier).cancel(),
                onAdd: () =>
                    ref.read(restTimerProvider.notifier).adjustSeconds(15),
                onRemove: () =>
                    ref.read(restTimerProvider.notifier).adjustSeconds(-15),
              ),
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
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      saved ? 'Workout saved.' : 'Workout discarded (no reps).',
                    ),
                  ),
                );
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
}

class _CameraView extends StatelessWidget {
  const _CameraView({
    required this.controller,
    required this.isInitialized,
    required this.onCameraError,
  });

  final CameraController? controller;
  final bool isInitialized;
  final VoidCallback onCameraError;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    if (controller == null || !isInitialized) {
      return Container(
        color: colors.surfaceContainerHighest,
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.videocam_off_rounded, size: 52),
              SizedBox(height: 12),
              Text('Initializing camera…'),
            ],
          ),
        ),
      );
    }

    final previewSize = controller!.value.previewSize;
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
          // Face detection overlay (bounding box drawn by ML Kit results).
          // The bounding box is not wired to live detections in this milestone;
          // the placeholder keeps the layout reserved for the next polish pass.
          const _FaceOverlayPlaceholder(),
        ],
      ),
    );
  }
}

class _FaceOverlayPlaceholder extends StatelessWidget {
  const _FaceOverlayPlaceholder();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      color: Colors.black.withValues(alpha: 0.25),
      child: Center(
        child: Container(
          width: 160,
          height: 160,
          decoration: BoxDecoration(
            border: Border.all(color: colors.primary, width: 2.5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Icon(Icons.face_rounded, color: Colors.white, size: 48),
        ),
      ),
    );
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

class _SessionBar extends StatelessWidget {
  const _SessionBar({required this.workoutState});

  final RepDetectorState workoutState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    String label;
    IconData icon;
    Color color;
    switch (workoutState.status) {
      case DetectorStatus.calibrating:
        label = 'Calibrating — hold the top plank position';
        icon = Icons.tune_rounded;
        color = colors.primary;
        break;
      case DetectorStatus.counting:
        label = 'Counting reps';
        icon = Icons.fitness_center_rounded;
        color = colors.primary;
        break;
      case DetectorStatus.noFace:
        label = 'No face detected — move into frame';
        icon = Icons.visibility_off_rounded;
        color = colors.onSurfaceVariant;
        break;
      case DetectorStatus.paused:
        label = 'Paused';
        icon = Icons.pause_circle_rounded;
        color = colors.onSurfaceVariant;
        break;
    }

    final sessionTime = workoutState.sessionStartedAt != null
        ? DateTime.now().difference(workoutState.sessionStartedAt!).inSeconds
        : 0;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
            ),
            Text(
              '${(sessionTime ~/ 60).toString().padLeft(2, '0')}:'
              '${(sessionTime % 60).toString().padLeft(2, '0')}',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RepCounter extends StatelessWidget {
  const _RepCounter({
    required this.count,
    required this.phase,
    required this.status,
    required this.justCounted,
  });

  final int count;
  final RepPhase phase;
  final DetectorStatus status;
  final bool justCounted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final counting = status == DetectorStatus.counting;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      transform: Matrix4.diagonal3Values(
        justCounted && counting ? 1.12 : 1.0,
        justCounted && counting ? 1.12 : 1.0,
        1.0,
      ),
      child: Column(
        children: [
          Text(
            counting ? (phase == RepPhase.down ? 'Down' : 'Up') : '—',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            count.toString(),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w900,
              color: colors.onSurface,
              letterSpacing: -2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'reps',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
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
    if (workoutState.status == DetectorStatus.calibrating) {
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
    required this.expired,
    required this.duration,
    required this.onCancel,
    required this.onAdd,
    required this.onRemove,
  });

  final Duration remaining;
  final bool isRunning;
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

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: expired ? colors.errorContainer : colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(
              expired ? Icons.timer_off_rounded : Icons.timer_rounded,
              color: expired
                  ? colors.onErrorContainer
                  : colors.onPrimaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    expired ? 'Rest timer finished' : 'Rest timer',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: expired
                          ? colors.onErrorContainer
                          : colors.onPrimaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    timeText,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      color: expired
                          ? colors.onErrorContainer
                          : colors.onPrimaryContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            if (isRunning)
              Column(
                children: [
                  _RestTimerButton(
                    icon: Icons.add_rounded,
                    label: '+15s',
                    onPressed: onAdd,
                    color: colors.onPrimaryContainer,
                  ),
                  const SizedBox(height: 6),
                  _RestTimerButton(
                    icon: Icons.remove_rounded,
                    label: '-15s',
                    onPressed: onRemove,
                    color: colors.onPrimaryContainer,
                  ),
                ],
              )
            else
              Column(
                children: [
                  _RestTimerButton(
                    icon: Icons.cancel_rounded,
                    label: 'Cancel',
                    onPressed: onCancel,
                    color: colors.onPrimaryContainer,
                  ),
                ],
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
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: color.withValues(alpha: 0.15),
        foregroundColor: color,
        minimumSize: const Size(72, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: Theme.of(context).textTheme.labelSmall,
      ),
      icon: Icon(icon, size: 16),
      label: Text(label),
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
        padding: const EdgeInsets.all(18),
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
                const SizedBox(width: 10),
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
            const SizedBox(height: 12),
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
                const SizedBox(width: 10),
                Expanded(
                  child: _ControlButton(
                    icon: Icons.add_circle_outline_rounded,
                    label: '+1 rep',
                    onPressed: onAddRep,
                    primary: false,
                    compact: true,
                  ),
                ),
                const SizedBox(width: 10),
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

    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        minimumSize: compact
            ? const Size(0, 40)
            : const Size(double.infinity, 54),
        side: BorderSide(color: colors.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
