import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../settings/presentation/settings_components.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/health_availability.dart';
import '../domain/health_connection_state.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import 'health_providers.dart';
import 'health_setup_sheet.dart';

/// Health section in Settings: connection status plus the guided setup sheet.
class HealthSettingsSection extends ConsumerStatefulWidget {
  const HealthSettingsSection({super.key});

  @override
  ConsumerState<HealthSettingsSection> createState() =>
      _HealthSettingsSectionState();
}

class _HealthSettingsSectionState extends ConsumerState<HealthSettingsSection>
    with WidgetsBindingObserver {
  bool _syncing = false;
  int _syncDone = 0;
  int _syncTotal = 0;
  String? _syncMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(healthConnectionProvider.notifier).refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final connection = ref.watch(healthConnectionProvider);
    final state = connection.value;
    final enabled = ref.watch(healthEnabledProvider);
    final readHeartRate = ref.watch(healthReadHeartRateProvider);
    final writeWorkouts = ref.watch(healthWriteWorkoutsProvider);
    final lastSync =
        ref.watch(healthLastSyncAtProvider) ?? state?.lastDataSeenAt;

    if (state != null && !state.isSupportedPlatform) {
      return const SizedBox.shrink();
    }
    if (state?.provider == HealthProviderKind.unsupported) {
      return const SizedBox.shrink();
    }

    final provider = state?.provider ?? HealthProviderKind.unsupported;
    final title = provider == HealthProviderKind.unsupported
        ? 'Health'
        : provider.label;
    final canSync =
        enabled &&
        readHeartRate &&
        !_syncing &&
        state != null &&
        state.availability.isAvailable;
    final pill = _pillLabel(
      state,
      enabled: enabled,
      readHeartRate: readHeartRate,
      writeWorkouts: writeWorkouts,
    );

    return SettingsSection(
      title: 'Health',
      child: Column(
        children: [
          SettingsTile(
            icon: Icons.monitor_heart_outlined,
            title: title,
            subtitle: _subtitle(
              state,
              provider,
              enabled: enabled,
              readHeartRate: readHeartRate,
              writeWorkouts: writeWorkouts,
              lastSync: lastSync,
            ),
            trailing: SettingsStatusPill(
              label: pill,
              semanticLabel: 'Health status: $pill',
            ),
            onTap: () => _openSheet(state, enabled),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: canSync ? _syncNow : null,
                      icon: _syncing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: const Text('Sync now'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _openSheet(state, enabled),
                      icon: const Icon(Icons.settings_outlined, size: 18),
                      label: Text(enabled ? 'Manage' : 'Set up'),
                    ),
                  ],
                ),
                if (_syncing) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: _syncTotal > 0
                          ? (_syncDone / _syncTotal).clamp(0.0, 1.0)
                          : null,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _syncTotal > 0
                        ? 'Synced $_syncDone of $_syncTotal workouts'
                        : 'Checking recent workouts…',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ] else if (_syncMessage != null && enabled) ...[
                  const SizedBox(height: 8),
                  Text(
                    _syncMessage!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _syncNow() async {
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _syncDone = 0;
      _syncTotal = 0;
      _syncMessage = null;
    });

    final controller = ref.read(heartRateSyncControllerProvider);
    try {
      if (ref.read(healthWriteWorkoutsProvider)) {
        unawaited(ref.read(workoutExportControllerProvider).processDue());
      }
      final processed = await controller.syncNow(
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _syncDone = done;
            _syncTotal = total;
          });
        },
      );
      if (!mounted) return;
      final String message;
      if (processed == 0) {
        message = 'No workouts need syncing.';
      } else if (_syncTotal > 0) {
        message = 'Synced $_syncDone of $_syncTotal workouts.';
      } else {
        message = 'Synced $processed workout${processed == 1 ? '' : 's'}.';
      }
      setState(() {
        _syncing = false;
        _syncMessage = message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncMessage = "Couldn't sync heart rate right now. Try again.";
      });
    }
  }

  void _openSheet(HealthConnectionState? state, bool enabled) {
    int? initialStep;
    if (state != null && state.availability.needsSetup) {
      initialStep = 1;
    } else if (state?.availability == HealthAvailability.unavailable) {
      initialStep = 1;
    } else if (enabled &&
        state != null &&
        state.availability.isAvailable &&
        (state.access.isGranted || state.lastDataSeenAt != null)) {
      initialStep = 4;
    } else if (enabled && state?.access.isDenied == true) {
      initialStep = 2;
    }
    showHealthSetupSheet(context, initialStep: initialStep);
  }

  static String _pillLabel(
    HealthConnectionState? state, {
    required bool enabled,
    required bool readHeartRate,
    required bool writeWorkouts,
  }) {
    if (!enabled || (!readHeartRate && !writeWorkouts)) return 'Off';
    if (state == null) return 'Checking…';

    switch (state.availability) {
      case HealthAvailability.needsInstall:
      case HealthAvailability.needsUpdate:
        return 'Setup required';
      case HealthAvailability.unsupportedOs:
      case HealthAvailability.unsupportedDevice:
      case HealthAvailability.unavailable:
        return 'Unavailable';
      case HealthAvailability.available:
        break;
    }

    if (state.access.isGranted || state.lastDataSeenAt != null) {
      if (writeWorkouts && state.workoutWriteGranted == false) {
        return 'Partial access';
      }
      return 'Connected';
    }
    if (state.access.isDenied) return 'Permission needed';
    return 'Not connected';
  }

  static String _subtitle(
    HealthConnectionState? state,
    HealthProviderKind provider, {
    required bool enabled,
    required bool readHeartRate,
    required bool writeWorkouts,
    required DateTime? lastSync,
  }) {
    if (!enabled) {
      return 'Turn on to add heart rate to your workouts';
    }
    if (state == null) {
      return provider.readDescription;
    }

    return switch (state.availability) {
      HealthAvailability.needsInstall =>
        'Install Health Connect to read heart rate for workouts',
      HealthAvailability.needsUpdate =>
        'Update Health Connect to read heart rate for workouts',
      HealthAvailability.unsupportedOs =>
        'Health data is not supported on this OS version',
      HealthAvailability.unsupportedDevice =>
        'Health Connect is not available in this profile',
      HealthAvailability.unavailable =>
        state.message ?? 'Health data is temporarily unavailable',
      HealthAvailability.available => _availableSubtitle(
        state,
        provider,
        readHeartRate: readHeartRate,
        writeWorkouts: writeWorkouts,
        lastSync: lastSync,
      ),
    };
  }

  static String _availableSubtitle(
    HealthConnectionState state,
    HealthProviderKind provider, {
    required bool readHeartRate,
    required bool writeWorkouts,
    required DateTime? lastSync,
  }) {
    if (!readHeartRate && !writeWorkouts) {
      return 'Heart-rate reading and workout saving are off';
    }
    if (writeWorkouts &&
        state.workoutWriteGranted == false &&
        (state.access.isGranted || state.lastDataSeenAt != null)) {
      return 'Heart rate connected · Workout saving needs permission';
    }
    if (state.access.isGranted || state.lastDataSeenAt != null) {
      final reading = readHeartRate
          ? provider.readDescription
          : 'Heart-rate reading is off';
      if (lastSync == null) return reading;
      return '$reading · ${_formatLastSync(lastSync)}';
    }
    if (state.access.isDenied) return 'Permission needed to read heart rate';
    return provider.readDescription;
  }

  static String _formatLastSync(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final sameDay =
        local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (sameDay) return 'Last sync $hh:$mm';
    return 'Last sync ${local.month}/${local.day} $hh:$mm';
  }
}
