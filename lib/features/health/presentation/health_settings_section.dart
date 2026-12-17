import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../settings/presentation/settings_components.dart';
import '../domain/health_availability.dart';
import '../domain/health_connection_state.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import 'health_providers.dart';

/// Read-only health status row. The guided setup flow is added in the next
/// milestone; this row proves platform readiness and permission detection.
class HealthSettingsSection extends ConsumerWidget {
  const HealthSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connection = ref.watch(healthConnectionProvider);
    final state = connection.value;

    if (state != null && !state.isSupportedPlatform) {
      return const SizedBox.shrink();
    }

    final provider = state?.provider ?? HealthProviderKind.unsupported;
    final title = provider == HealthProviderKind.unsupported
        ? 'Health'
        : provider.label;

    return SettingsSection(
      title: 'Health',
      child: SettingsTile(
        icon: Icons.monitor_heart_outlined,
        title: title,
        subtitle: _subtitle(state, provider),
        trailing: SettingsStatusPill(
          label: _pillLabel(state),
          semanticLabel: 'Health status: ${_pillLabel(state)}',
        ),
      ),
    );
  }

  static String _pillLabel(HealthConnectionState? state) {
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

    if (state.access == HealthReadAccess.granted ||
        state.lastDataSeenAt != null) {
      return 'Connected';
    }
    if (state.access == HealthReadAccess.denied) return 'Not connected';
    return 'Not connected';
  }

  static String _subtitle(
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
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
      HealthAvailability.available => switch (state.access) {
        HealthReadAccess.granted => provider.readDescription,
        HealthReadAccess.denied => 'Permission not granted yet',
        HealthReadAccess.requested ||
        HealthReadAccess.unknown ||
        HealthReadAccess.notRequested => provider.readDescription,
      },
    };
  }
}
