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
            child: Align(
              alignment: Alignment.centerLeft,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        ref.read(healthConnectionProvider.notifier).refresh(),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Refresh'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _openSheet(state, enabled),
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: Text(enabled ? 'Manage' : 'Set up'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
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
