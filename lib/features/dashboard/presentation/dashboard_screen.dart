import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/workout_repository_provider.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/goal_progress.dart';
import '../../../domain/models/goal_targets.dart';
import '../../settings/presentation/settings_providers.dart';
import '../../workout/domain/rep_counting_mode.dart';

/// Home dashboard. Shows real totals and streak from the local database.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dashboardAsync = ref.watch(dashboardDataProvider);

    return SafeArea(
      child: dashboardAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load dashboard: $e')),
        data: (data) {
          final vacationLabel = switch (data.activeVacation?.mode) {
            VacationMode.vacation => 'Vacation mode active',
            VacationMode.sickness => 'Sickness mode active',
            null => null,
          };

          final goal = data.goals;
          final goalProgress = data.goalProgress;
          final todayUnit =
              goal.period == GoalPeriod.daily && goal.target != null
              ? '/ ${goal.target}'
              : 'reps';

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'PUSHUP TRACKER',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.6,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Let\'s get moving.',
                          style: theme.textTheme.headlineMedium,
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Icon(
                      Icons.fitness_center_rounded,
                      color: colors.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
              if (vacationLabel != null) ...[
                const SizedBox(height: 16),
                _VacationBanner(label: vacationLabel),
              ],
              const SizedBox(height: 24),
              _StartWorkoutCard(
                onStart: () {
                  final mode = ref.read(savedRepCountingModeProvider);
                  context.push(
                    mode == RepCountingMode.manual ? '/workout' : '/countdown',
                  );
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _MetricCard(
                      label: 'Today',
                      value: '${data.todayTotal}',
                      unit: todayUnit,
                      icon: Icons.sports_gymnastics_rounded,
                      accent: colors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _MetricCard(
                      label: 'Streak',
                      value: data.streak.trackingEnabled
                          ? '${data.streak.currentStreak}'
                          : '—',
                      unit: data.streak.trackingEnabled ? 'days' : 'daily goal',
                      icon: Icons.local_fire_department_rounded,
                      accent: colors.tertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _GoalProgressCard(
                onOpenSettings: () => context.go('/settings'),
                goal: goal,
                progress: goalProgress,
                todayTotal: data.todayTotal,
                weekTotal: data.weekTotal,
                monthTotal: data.monthTotal,
              ),
              const SizedBox(height: 16),
              _RecentSessionsCard(
                sessions: data.recentSessions
                    .map(
                      (s) =>
                          _RecentSession(reps: s.repCount, when: s.completedAt),
                    )
                    .toList(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _VacationBanner extends StatelessWidget {
  const _VacationBanner({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.tertiaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.beach_access_rounded, color: colors.onTertiaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$label — your streak is protected.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: colors.onTertiaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StartWorkoutCard extends StatelessWidget {
  const _StartWorkoutCard({required this.onStart});
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.tertiary],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -28,
            bottom: -34,
            child: Icon(
              Icons.sports_gymnastics_rounded,
              size: 190,
              color: Colors.white.withValues(alpha: 0.14),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'CAMERA POWERED',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.3,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Every rep\ncounts.',
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: Colors.white,
                    height: 0.98,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Prop up your phone and let the camera count '
                  'push-ups while you focus on form.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.88),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: onStart,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: colors.primary,
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Start workout'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
    required this.unit,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: accent, size: 22),
            const SizedBox(height: 16),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                text: value,
                style: theme.textTheme.headlineMedium,
                children: [
                  TextSpan(
                    text: ' $unit',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalProgressCard extends StatelessWidget {
  const _GoalProgressCard({
    required this.onOpenSettings,
    required this.goal,
    required this.progress,
    required this.todayTotal,
    required this.weekTotal,
    required this.monthTotal,
  });

  final VoidCallback onOpenSettings;
  final GoalTargets goal;
  final GoalProgress? progress;
  final int todayTotal;
  final int weekTotal;
  final int monthTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasGoal = goal.isSet && progress != null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Goal progress',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: onOpenSettings,
                  child: Text(hasGoal ? 'Change goal' : 'Set goal'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (!hasGoal)
              Text(
                'No goal set yet. Choose a daily, weekly, or monthly goal to track your progress.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  height: 1.4,
                ),
              )
            else ...[
              _ProgressRow(
                label: goal.period!.label,
                value: '${progress!.achieved} / ${progress!.target}',
                progress: progress!.fraction,
              ),
              const SizedBox(height: 10),
              Text(
                _supportingText(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _supportingText() {
    switch (goal.period!) {
      case GoalPeriod.daily:
        return 'Today: $todayTotal reps';
      case GoalPeriod.weekly:
        return 'This week: $weekTotal reps · Today: $todayTotal reps';
      case GoalPeriod.monthly:
        return 'This month: $monthTotal reps · This week: $weekTotal reps';
    }
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    required this.value,
    required this.progress,
  });
  final String label;
  final String value;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: colors.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}

class _RecentSession {
  const _RecentSession({required this.reps, required this.when});
  final int reps;
  final DateTime when;
}

class _RecentSessionsCard extends StatelessWidget {
  const _RecentSessionsCard({required this.sessions});
  final List<_RecentSession> sessions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Recent sessions', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            if (sessions.isEmpty)
              Text(
                'No sessions yet. Finish a workout to see it here.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              for (final s in sessions.take(5)) ...[
                Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${s.reps} reps',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      _formatWhen(s.when),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
          ],
        ),
      ),
    );
  }

  static String _formatWhen(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    if (sameDay) return 'Today $hh:$mm';
    return '${local.month}/${local.day} $hh:$mm';
  }
}
