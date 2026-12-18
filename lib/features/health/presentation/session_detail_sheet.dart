import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/workout_session_record.dart';
import '../../settings/presentation/settings_providers.dart';
import '../data/session_health_repository.dart';
import '../domain/heart_rate_summary.dart';
import '../domain/heart_rate_sync_status.dart';
import 'health_providers.dart';

/// Opens the workout detail sheet with heart-rate summary and sparkline.
Future<void> showSessionDetailSheet(
  BuildContext context, {
  required WorkoutSessionRecord session,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SessionDetailSheet(session: session),
  );
}

class SessionDetailSheet extends ConsumerStatefulWidget {
  const SessionDetailSheet({super.key, required this.session});

  final WorkoutSessionRecord session;

  @override
  ConsumerState<SessionDetailSheet> createState() => _SessionDetailSheetState();
}

class _SessionDetailSheetState extends ConsumerState<SessionDetailSheet> {
  bool _busy = false;

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(heartRateSyncControllerProvider)
          .syncSessionNow(widget.session.id);
    } catch (_) {
      // The persisted sync row carries the failure state shown in the sheet.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final session = widget.session;
    final summary = ref
        .watch(sessionHeartRateSummaryProvider(session.id))
        .value;
    final entry = ref.watch(sessionHeartRateEntryProvider(session.id)).value;
    final enabled = ref.watch(healthEnabledProvider);
    final readHeartRate = ref.watch(healthReadHeartRateProvider);
    final connection = ref.watch(healthConnectionProvider).value;
    final supported = connection == null || connection.isSupportedPlatform;
    final showHealth = enabled && supported;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.fitness_center_rounded,
                      color: colors.onPrimaryContainer,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${session.repCount} reps',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _formatDateTime(session.completedAt),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _InfoPill(
                    icon: Icons.timer_outlined,
                    label: _durationLabel(session),
                  ),
                ],
              ),
              if (showHealth) ...[
                const SizedBox(height: 22),
                Row(
                  children: [
                    Icon(
                      Icons.favorite_outline_rounded,
                      color: colors.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text('Heart rate', style: theme.textTheme.titleMedium),
                  ],
                ),
                const SizedBox(height: 12),
                if (summary != null)
                  _SummaryView(
                    summary: summary,
                    busy: _busy,
                    onRefresh: _refresh,
                  )
                else
                  _buildStatusView(
                    context,
                    entry: entry,
                    enabled: enabled,
                    readHeartRate: readHeartRate,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusView(
    BuildContext context, {
    required HeartRateSyncEntry? entry,
    required bool enabled,
    required bool readHeartRate,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (_busy ||
        entry?.status == HeartRateSyncStatus.pending ||
        entry?.status == HeartRateSyncStatus.fetching) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Row(
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Heart rate syncing…',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (entry == null) {
      if (!enabled || !readHeartRate) {
        return _EmptyHeartRate(
          title: 'Heart rate was not fetched for this workout',
          message:
              'Heart-rate sync is off. Turn it on in Settings → Health to '
              'fetch heart rate for this workout.',
        );
      }
      return _EmptyHeartRate(
        title: 'Heart rate was not fetched for this workout',
        message:
            'Fetch heart rate for the time window of this workout from your '
            'watch or strap data.',
        action: FilledButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.favorite_outline_rounded, size: 18),
          label: const Text('Fetch heart rate for this workout'),
        ),
      );
    }

    switch (entry.status) {
      case HeartRateSyncStatus.noData:
        return _EmptyHeartRate(
          title: 'No heart rate recorded for this workout',
          message:
              'A watch workout or chest strap produces dense data; a short '
              'session without one may have sparse coverage. If your watch '
              'syncs later, try refreshing.',
          action: OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh heart rate'),
          ),
        );
      case HeartRateSyncStatus.permissionDenied:
        return _EmptyHeartRate(
          title: 'Heart rate unavailable',
          message:
              'Heart-rate permission is needed. Reconnect in Settings → '
              'Health to allow access, then refresh.',
          action: OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh heart rate'),
          ),
        );
      case HeartRateSyncStatus.unavailable:
      case HeartRateSyncStatus.skipped:
        return _EmptyHeartRate(
          title: 'Heart rate unavailable',
          message:
              entry.lastError ??
              'Health data is temporarily unavailable for this workout.',
          action: OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh heart rate'),
          ),
        );
      case HeartRateSyncStatus.failed:
        return _EmptyHeartRate(
          title: "Couldn't fetch heart rate",
          message:
              entry.lastError ??
              'Something went wrong reading heart rate for this workout.',
          action: OutlinedButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh heart rate'),
          ),
        );
      case HeartRateSyncStatus.complete:
        // The summary stream may still be loading its sample series.
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: CircularProgressIndicator()),
        );
      case HeartRateSyncStatus.pending:
      case HeartRateSyncStatus.fetching:
        return const SizedBox.shrink();
    }
  }

  static String _durationLabel(WorkoutSessionRecord session) {
    var seconds = session.durationSeconds;
    final started = session.startedAt;
    if (seconds == null && started != null) {
      seconds = session.completedAt.difference(started).inSeconds;
    }
    if (seconds == null || seconds < 0) return '—';
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    if (minutes == 0) return '${remainder}s';
    return '${minutes}m ${remainder.toString().padLeft(2, '0')}s';
  }

  static String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final date = '${local.month}/${local.day}/${local.year}';
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    return sameDay ? 'Today $hh:$mm' : '$date $hh:$mm';
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({
    required this.summary,
    required this.busy,
    required this.onRefresh,
  });

  final HeartRateSummary summary;
  final bool busy;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sources = summary.sourceNames.where((s) => s.trim().isNotEmpty);
    final coverageText = _formatDuration(summary.coverage);
    final sampleWord = summary.sampleCount == 1 ? 'sample' : 'samples';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                label: 'Avg',
                value: '${summary.averageBpm} bpm',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricTile(label: 'Min', value: '${summary.minBpm} bpm'),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _MetricTile(label: 'Max', value: '${summary.maxBpm} bpm'),
            ),
          ],
        ),
        if (summary.confidence == HeartRateConfidence.low) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Limited data',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        _HeartRateSparkline(summary: summary),
        const SizedBox(height: 12),
        Text(
          '$coverageText coverage · ${summary.sampleCount} $sampleWord',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (sources.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            'Source: ${sources.join(', ')}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: busy ? null : onRefresh,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Refresh heart rate'),
          ),
        ),
      ],
    );
  }

  static String _formatDuration(Duration duration) {
    final seconds = duration.inSeconds;
    if (seconds < 60) return '${seconds}s';
    final minutes = seconds ~/ 60;
    final remainder = seconds % 60;
    return '${minutes}m ${remainder.toString().padLeft(2, '0')}s';
  }
}

class _HeartRateSparkline extends StatelessWidget {
  const _HeartRateSparkline({required this.summary});

  final HeartRateSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final semanticLabel =
        'Heart rate over time. Average ${summary.averageBpm} bpm, '
        'minimum ${summary.minBpm} bpm, maximum ${summary.maxBpm} bpm.';

    if (summary.samples.length < 2) {
      return Semantics(
        label: semanticLabel,
        child: Container(
          height: 96,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Text(
            'Not enough samples for a chart.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final sorted = [...summary.samples]..sort((a, b) => a.at.compareTo(b.at));
    final first = sorted.first.at;
    final spots = [
      for (final sample in sorted)
        FlSpot(
          sample.at.difference(first).inSeconds.toDouble(),
          sample.bpm.toDouble(),
        ),
    ];
    final minY = math.max(0, summary.minBpm - 8).toDouble();
    final maxY = (summary.maxBpm + 8).toDouble();

    return Semantics(
      label: semanticLabel,
      child: ExcludeSemantics(
        child: SizedBox(
          height: 128,
          child: LineChart(
            LineChartData(
              minY: minY,
              maxY: maxY,
              gridData: const FlGridData(show: false),
              borderData: FlBorderData(show: false),
              titlesData: const FlTitlesData(show: false),
              lineTouchData: const LineTouchData(enabled: false),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: false,
                  color: colors.primary,
                  barWidth: 2.5,
                  dotData: FlDotData(show: spots.length <= 24),
                  belowBarData: BarAreaData(
                    show: true,
                    color: colors.primary.withValues(alpha: 0.12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyHeartRate extends StatelessWidget {
  const _EmptyHeartRate({
    required this.title,
    required this.message,
    this.action,
  });

  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.45,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: colors.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
