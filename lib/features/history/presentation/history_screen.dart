import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/workout_repository.dart';
import '../../../data/repositories/workout_repository_provider.dart';
import '../../../domain/models/local_date.dart';
import '../../../domain/models/workout_session_record.dart';
import '../../health/domain/heart_rate_sync_status.dart';
import '../../health/presentation/health_providers.dart';
import '../../health/presentation/session_detail_sheet.dart';
import '../../settings/presentation/settings_providers.dart';

/// Session history and 7-day analytics.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(healthEnabledProvider) &&
          ref.read(healthWriteWorkoutsProvider)) {
        unawaited(ref.read(workoutExportControllerProvider).processDue());
      }
      if (!ref.read(healthEnabledProvider) ||
          !ref.read(healthReadHeartRateProvider)) {
        return;
      }
      final controller = ref.read(heartRateSyncControllerProvider);
      unawaited(() async {
        await controller.processDue();
        await controller.backfill();
      }());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sessionsAsync = ref.watch(recentSessionsProvider);
    final totalsAsync = ref.watch(dailyTotals7Provider);
    final healthEnabled = ref.watch(healthEnabledProvider);
    final readHeartRate = ref.watch(healthReadHeartRateProvider);
    final connection = ref.watch(healthConnectionProvider).value;
    final showHeartRate =
        healthEnabled &&
        readHeartRate &&
        (connection == null || connection.isSupportedPlatform);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text('History', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Sessions, trends and personal bests.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          _SevenDayChartCard(totalsAsync: totalsAsync),
          const SizedBox(height: 16),
          Text('Recent sessions', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          sessionsAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => _EmptyCard(message: 'Could not load sessions: $e'),
            data: (sessions) {
              if (sessions.isEmpty) {
                return const _EmptyCard(
                  message: 'No workouts yet. Finish your first camera session and your progress will show up here.',
                );
              }
              return Column(
                children: [
                  for (final s in sessions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _SessionTile(
                        session: s,
                        showHeartRate: showHeartRate,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SevenDayChartCard extends StatelessWidget {
  const _SevenDayChartCard({required this.totalsAsync});
  final AsyncValue<List<DailyTotalPoint>> totalsAsync;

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
            Row(
              children: [
                Icon(Icons.bar_chart_rounded, color: colors.primary),
                const SizedBox(width: 10),
                Text('Last 7 days', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Daily push-up totals.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              height: 180,
              child: totalsAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('Chart unavailable: $e')),
                data: (points) {
                  final maxY = points.fold<int>(
                    0,
                    (m, p) => p.total > m ? p.total : m,
                  );
                  final top = (maxY <= 0 ? 10 : (maxY * 1.2).ceil()).toDouble();
                  return BarChart(
                    BarChartData(
                      maxY: top,
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 28,
                            interval: top / 2,
                            getTitlesWidget: (value, meta) => Text(
                              value.toInt().toString(),
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (value, meta) {
                              final i = value.toInt();
                              if (i < 0 || i >= points.length) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  _weekdayLabel(points[i].date),
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < points.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: points[i].total.toDouble(),
                                width: 18,
                                borderRadius: BorderRadius.circular(6),
                                color:
                                    points[i].date ==
                                        LocalDate.fromDateTime(DateTime.now())
                                    ? colors.primary
                                    : colors.primary.withValues(alpha: 0.45),
                              ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _weekdayLabel(LocalDate date) {
    const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return labels[date.weekday - 1];
  }
}

class _SessionTile extends StatelessWidget {
  const _SessionTile({required this.session, required this.showHeartRate});

  final WorkoutSessionRecord session;
  final bool showHeartRate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final heartRateLine = showHeartRate
        ? _buildHeartRateLine(theme, colors)
        : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showSessionDetailSheet(context, session: session),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            crossAxisAlignment: heartRateLine == null
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.fitness_center_rounded,
                  color: colors.onPrimaryContainer,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${session.repCount} reps',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatWhen(session.completedAt),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (heartRateLine != null) ...[
                      const SizedBox(height: 6),
                      heartRateLine,
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget? _buildHeartRateLine(ThemeData theme, ColorScheme colors) {
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final summary = session.heartRate;
    if (summary != null) {
      return Row(
        children: [
          Icon(Icons.favorite_rounded, size: 13, color: colors.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              '${summary.averageBpm} bpm avg · ${summary.maxBpm} max',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      );
    }

    switch (session.heartRateStatus) {
      case HeartRateSyncStatus.pending:
      case HeartRateSyncStatus.fetching:
        return Row(
          children: [
            ExcludeSemantics(
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(child: Text('Heart rate syncing…', style: mutedStyle)),
          ],
        );
      case HeartRateSyncStatus.noData:
        return Text('No heart rate recorded', style: mutedStyle);
      case HeartRateSyncStatus.permissionDenied:
      case HeartRateSyncStatus.unavailable:
      case HeartRateSyncStatus.failed:
      case HeartRateSyncStatus.skipped:
        return Text('Heart rate unavailable', style: mutedStyle);
      case HeartRateSyncStatus.complete:
      case null:
        return null;
    }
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
    return '${local.month}/${local.day}/${local.year} $hh:$mm';
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          children: [
            Icon(
              Icons.insights_rounded,
              size: 40,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
