import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/repositories/workout_repository_provider.dart';
import '../../settings/presentation/privacy_policy_screen.dart';
import '../../settings/presentation/settings_providers.dart';
import '../data/health_service.dart';
import '../data/health_service_provider.dart';
import '../domain/health_availability.dart';
import '../domain/health_connection_state.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import '../domain/heart_rate_sample.dart';
import 'health_providers.dart';

/// Opens the guided health setup/manage sheet.
Future<void> showHealthSetupSheet(BuildContext context, {int? initialStep}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => HealthSetupSheet(initialStep: initialStep),
  );
}

class HealthSetupSheet extends ConsumerStatefulWidget {
  const HealthSetupSheet({super.key, this.initialStep});

  final int? initialStep;

  @override
  ConsumerState<HealthSetupSheet> createState() => _HealthSetupSheetState();
}

class _HealthSetupSheetState extends ConsumerState<HealthSetupSheet> {
  static const _stepCount = 5;

  late int _step;
  bool _requesting = false;
  bool _verifying = false;
  bool _requestAttempted = false;
  bool _writeUpdating = false;
  HealthReadAccess? _requestResult;
  HeartRateReadResult? _verifyResult;
  String? _inlineMessage;
  bool _backfilling = false;
  int _backfillDone = 0;
  int _backfillTotal = 0;
  bool _clearing = false;
  String? _dataMessage;

  bool _touched = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialStep;
    if (initial != null) {
      _step = initial;
    } else {
      _step = 0;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _resolveDefaultStep(),
      );
    }
    if (_step == 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runVerification());
    }
  }

  Future<void> _resolveDefaultStep() async {
    final connection = await ref.read(healthConnectionProvider.future);
    final enabled = ref.read(healthEnabledProvider);
    var step = 0;
    if (connection.availability.needsSetup) {
      step = 1;
    } else if (connection.isSupportedPlatform &&
        connection.availability.isAvailable &&
        enabled &&
        (connection.access.isGranted || connection.lastDataSeenAt != null)) {
      step = 4;
    } else if (enabled && connection.access.isDenied) {
      step = 2;
    }
    if (!mounted || _touched || step == 0) return;
    _goTo(step);
  }

  void _goTo(int step) {
    _touched = true;
    setState(() {
      _step = step;
      _inlineMessage = null;
    });
    if (step == 3) {
      _runVerification();
    }
  }

  Future<void> _acceptValuePrivacy() async {
    ref.read(healthEnabledProvider.notifier).set(true);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.healthEnabled, 'true');
    if (!mounted) return;
    _goTo(1);
  }

  Future<void> _requestAccess() async {
    if (_requesting) return;
    setState(() {
      _requesting = true;
      _requestAttempted = true;
      _inlineMessage = null;
    });

    final includeWrite = ref.read(healthWriteWorkoutsProvider);
    final result = await ref
        .read(healthConnectionProvider.notifier)
        .requestAccess(includeWorkoutWrite: includeWrite);
    if (!mounted) return;
    setState(() {
      _requesting = false;
      _requestResult = result;
    });

    if (result == HealthReadAccess.granted ||
        result == HealthReadAccess.requested) {
      _triggerAutoSync();
      _goTo(3);
    }
  }

  Future<void> _runVerification() async {
    if (_verifying) return;
    setState(() {
      _verifying = true;
      _inlineMessage = null;
    });

    final now = DateTime.now();
    final result = await ref
        .read(healthServiceProvider)
        .readHeartRate(
          start: now.subtract(const Duration(hours: 48)),
          end: now,
        );
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _verifyResult = result;
    });

    if (result.status == HeartRateReadStatus.success &&
        result.samples.isNotEmpty) {
      final seenAt = DateTime.now();
      ref.read(healthConnectionProvider.notifier).markDataSeen(seenAt);
      ref.read(healthLastSyncAtProvider.notifier).set(seenAt);
      await ref
          .read(workoutRepositoryProvider)
          .saveSetting(
            PrefKeys.healthLastSyncAt,
            seenAt.toUtc().toIso8601String(),
          );
      _triggerAutoSync();
    }
  }

  Future<void> _openSystemSettings() async {
    await ref.read(healthServiceProvider).openSystemSettings();
  }

  Future<void> _installHealthConnect() async {
    await ref.read(healthServiceProvider).installHealthConnect();
  }

  Future<void> _setReadHeartRate(bool value) async {
    ref.read(healthReadHeartRateProvider.notifier).set(value);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.healthReadHeartRate, value.toString());
    if (value) _triggerAutoSync();
  }

  void _triggerAutoSync() {
    final enabled = ref.read(healthEnabledProvider);
    if (!enabled) return;
    if (ref.read(healthWriteWorkoutsProvider)) {
      unawaited(ref.read(workoutExportControllerProvider).processDue());
    }
    if (!ref.read(healthReadHeartRateProvider)) return;
    final controller = ref.read(heartRateSyncControllerProvider);
    final days = ref.read(healthBackfillDaysProvider);
    unawaited(() async {
      await controller.processDue();
      await controller.backfill(days: days);
    }());
  }

  Future<void> _syncPastWorkouts() async {
    if (_backfilling) return;
    setState(() {
      _backfilling = true;
      _backfillDone = 0;
      _backfillTotal = 0;
      _dataMessage = null;
    });

    final controller = ref.read(heartRateSyncControllerProvider);
    try {
      final processed = await controller.backfill(
        days: ref.read(healthBackfillDaysProvider),
        force: true,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _backfillDone = done;
            _backfillTotal = total;
          });
        },
      );
      if (!mounted) return;
      final String message;
      if (processed == 0) {
        message = 'No workouts need syncing.';
      } else if (_backfillTotal > 0) {
        message = 'Synced $_backfillDone of $_backfillTotal workouts.';
      } else {
        message = 'Synced $processed workout${processed == 1 ? '' : 's'}.';
      }
      setState(() {
        _backfilling = false;
        _dataMessage = message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _backfilling = false;
        _dataMessage = "Couldn't sync past workouts right now. Try again.";
      });
    }
  }

  Future<void> _clearImportedData() async {
    if (_clearing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear imported heart rate data?'),
        content: const Text(
          'This removes heart-rate summaries and samples stored by PushUp '
          'Tracker on this device. Your workouts and any data in Apple Health '
          'or Health Connect are not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Clear data'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _clearing = true;
      _dataMessage = null;
    });
    try {
      await ref.read(sessionHealthRepositoryProvider).clearAllImportedData();
      if (!mounted) return;
      setState(() {
        _clearing = false;
        _dataMessage = 'Imported heart rate data cleared.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _clearing = false;
        _dataMessage = "Couldn't clear imported data. Try again.";
      });
    }
  }

  Future<void> _setWriteWorkouts(bool value) async {
    final repo = ref.read(workoutRepositoryProvider);
    if (!value) {
      ref.read(healthWriteWorkoutsProvider.notifier).set(false);
      await repo.saveSetting(PrefKeys.healthWriteWorkouts, 'false');
      return;
    }

    setState(() {
      _writeUpdating = true;
      _inlineMessage = null;
    });
    ref.read(healthWriteWorkoutsProvider.notifier).set(true);
    await repo.saveSetting(PrefKeys.healthWriteWorkouts, 'true');

    final readResult = await ref
        .read(healthConnectionProvider.notifier)
        .requestAccess(includeWorkoutWrite: true);
    if (!mounted) return;

    final connection = ref.read(healthConnectionProvider).value;
    final provider = connection?.provider ?? HealthProviderKind.appleHealth;
    final writeDenied =
        readResult == HealthReadAccess.denied ||
        connection?.workoutWriteGranted == false;

    if (writeDenied) {
      ref.read(healthWriteWorkoutsProvider.notifier).set(false);
      await repo.saveSetting(PrefKeys.healthWriteWorkouts, 'false');
    }

    setState(() {
      _writeUpdating = false;
      _inlineMessage = writeDenied
          ? 'Workout saving permission was not granted. '
                'You can allow it in ${provider.label}.'
          : null;
    });
  }

  Future<void> _turnOffIntegration() async {
    ref.read(healthEnabledProvider.notifier).set(false);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.healthEnabled, 'false');
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final connection = ref.watch(healthConnectionProvider);
    final state = connection.value;
    final provider = state?.provider ?? HealthProviderKind.appleHealth;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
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
                    Icon(Icons.monitor_heart_outlined, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        provider.label,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Text(
                      'Step ${_step + 1} of $_stepCount',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ..._buildStep(context, state, provider),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStep(
    BuildContext context,
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
    return switch (_step) {
      0 => _buildValuePrivacy(context, provider),
      1 => _buildReadiness(context, state, provider),
      2 => _buildPermissions(context, state, provider),
      3 => _buildVerify(context, state, provider),
      _ => _buildPreferences(context, state, provider),
    };
  }

  List<Widget> _buildValuePrivacy(
    BuildContext context,
    HealthProviderKind provider,
  ) {
    return [
      const _SheetTitle('Add heart rate to your workouts'),
      const SizedBox(height: 10),
      const _SheetBody(
        'PushUp Tracker can read heart rate recorded by your watch or strap '
        'during each workout. Data is read on-device and stored only in this '
        'app.',
      ),
      const SizedBox(height: 12),
      const _SheetBody(
        'For the most complete heart-rate data, start a workout on your watch '
        'or use a chest strap. A short push-up session without one may have '
        'sparse coverage.',
      ),
      const SizedBox(height: 12),
      const _SheetBody(
        'PushUp Tracker never sells your health data and never uses it for '
        'advertising.',
      ),
      if (provider == HealthProviderKind.healthConnect) ...[
        const SizedBox(height: 12),
        const _InfoCard(
          icon: Icons.info_outline_rounded,
          text:
              'On Android, PushUp Tracker uses Health Connect. Google Fit is '
              'being retired; Health Connect is the supported platform.',
        ),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const PrivacyPolicyScreen(),
            ),
          ),
          icon: const Icon(Icons.privacy_tip_outlined, size: 18),
          label: const Text('Read privacy policy'),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _acceptValuePrivacy,
        child: const Text('Continue'),
      ),
      const SizedBox(height: 8),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Not now'),
      ),
    ];
  }

  List<Widget> _buildReadiness(
    BuildContext context,
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
    if (state == null) {
      return const [
        _SheetTitle('Checking platform readiness'),
        SizedBox(height: 20),
        Center(child: CircularProgressIndicator()),
      ];
    }

    return switch (state.availability) {
      HealthAvailability.available => [
        _SheetTitle('${provider.label} is ready'),
        const SizedBox(height: 10),
        _SheetBody(
          provider == HealthProviderKind.appleHealth
              ? 'Apple Health is available on this iPhone. The next step asks '
                    'for Heart Rate read access.'
              : 'Health Connect is available on this Android device. The next '
                    'step asks for Heart rate read access.',
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: () => _goTo(2), child: const Text('Continue')),
        const SizedBox(height: 8),
        _BackButton(onPressed: () => _goTo(0)),
      ],
      HealthAvailability.needsInstall || HealthAvailability.needsUpdate => [
        _SheetTitle(
          state.availability == HealthAvailability.needsUpdate
              ? 'Update Health Connect'
              : 'Health Connect is required on this Android version',
        ),
        const SizedBox(height: 10),
        const _SheetBody(
          'Health Connect is the Android health data hub. Install or update it '
          'from Google Play, then come back and check again.',
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _installHealthConnect,
          icon: const Icon(Icons.download_rounded),
          label: Text(
            state.availability == HealthAvailability.needsUpdate
                ? 'Update Health Connect'
                : 'Install Health Connect',
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () =>
              ref.read(healthConnectionProvider.notifier).refresh(),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Check again'),
        ),
        const SizedBox(height: 8),
        _BackButton(onPressed: () => _goTo(0)),
      ],
      HealthAvailability.unsupportedDevice => [
        const _SheetTitle('Health Connect is not available here'),
        const SizedBox(height: 10),
        const _SheetBody(
          'Health Connect cannot be used in a work profile, Android private '
          'space, or on a device without Health Connect support. The rest of '
          'PushUp Tracker works normally without heart rate.',
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      HealthAvailability.unsupportedOs => [
        const _SheetTitle('Health data is not supported'),
        const SizedBox(height: 10),
        const _SheetBody(
          'This OS version is not supported for heart-rate integration. The '
          'rest of PushUp Tracker works normally without heart rate.',
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      HealthAvailability.unavailable => [
        const _SheetTitle('Health platform unavailable'),
        const SizedBox(height: 10),
        _SheetBody(
          state.message ?? 'The health platform is temporarily unavailable.',
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () =>
              ref.read(healthConnectionProvider.notifier).refresh(),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
        const SizedBox(height: 8),
        _BackButton(onPressed: () => _goTo(0)),
      ],
    };
  }

  List<Widget> _buildPermissions(
    BuildContext context,
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
    if (_requesting) {
      return [
        const _SheetTitle('Requesting access'),
        const SizedBox(height: 20),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: 12),
        const _SheetBody(
          'Follow the system prompt to allow heart-rate access.',
        ),
      ];
    }

    final result = _requestResult;
    final granted =
        result == HealthReadAccess.granted ||
        result == HealthReadAccess.requested ||
        state?.access == HealthReadAccess.granted;
    final denied = result == HealthReadAccess.denied;

    if (granted) {
      return [
        _SheetTitle(
          result == HealthReadAccess.requested
              ? 'Request completed'
              : 'Heart-rate access allowed',
        ),
        const SizedBox(height: 10),
        _SheetBody(
          provider == HealthProviderKind.appleHealth &&
                  result == HealthReadAccess.requested
              ? 'Apple Health does not reveal whether read access was granted. '
                    'The connection test in the next step checks whether data '
                    'is available.'
              : 'PushUp Tracker can read heart rate for your workout windows.',
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => _goTo(3),
          child: const Text('Continue to test connection'),
        ),
      ];
    }

    if (denied) {
      return [
        const _SheetTitle('Permission not granted'),
        const SizedBox(height: 10),
        _SheetBody(_permissionDeniedCopy(provider)),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _openSystemSettings,
          icon: const Icon(Icons.settings_outlined),
          label: Text(provider.openSettingsLabel),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _requestAccess,
          child: const Text('Try again'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => _goTo(3),
          child: const Text('Continue without access'),
        ),
      ];
    }

    return [
      const _SheetTitle('Allow heart rate access'),
      const SizedBox(height: 10),
      _SheetBody(
        provider == HealthProviderKind.appleHealth
            ? 'The next system sheet asks for Heart Rate read access. Apple '
                  'Health does not tell apps whether read access was granted, '
                  'so the connection test will check for data.'
            : 'The next Health Connect sheet asks for Heart rate read access. '
                  'You can change this later in Health Connect.',
      ),
      if (_requestAttempted && state?.access == HealthReadAccess.denied) ...[
        const SizedBox(height: 12),
        const _InfoCard(
          icon: Icons.info_outline_rounded,
          text:
              'Access is currently not granted. You can try again or open the '
              'health settings to allow Heart rate for PushUp Tracker.',
        ),
      ],
      const SizedBox(height: 20),
      FilledButton(
        onPressed: _requestAccess,
        child: Text(
          provider == HealthProviderKind.appleHealth
              ? 'Allow Apple Health access'
              : 'Allow Health Connect access',
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _openSystemSettings,
        icon: const Icon(Icons.settings_outlined),
        label: Text(provider.openSettingsLabel),
      ),
      const SizedBox(height: 8),
      _BackButton(onPressed: () => _goTo(1)),
    ];
  }

  String _permissionDeniedCopy(HealthProviderKind provider) {
    if (provider == HealthProviderKind.appleHealth) {
      return 'Apple Health did not complete the permission request. If '
          'PushUp Tracker is not listed in Health → Sharing → Apps, make '
          'sure this build has the HealthKit capability and reinstall it, '
          'then tap Try again. Otherwise enable Heart rate in Health → '
          'Sharing → Apps → PushUp Tracker.';
    }
    return 'Heart-rate access was not granted. Open Health Connect → App '
        'permissions → PushUp Tracker and allow Heart rate. PushUp Tracker '
        'will not ask again automatically.';
  }

  List<Widget> _buildVerify(
    BuildContext context,
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
    if (_verifying || _verifyResult == null) {
      return [
        const _SheetTitle('Test connection'),
        const SizedBox(height: 20),
        const Center(child: CircularProgressIndicator()),
        const SizedBox(height: 12),
        const _SheetBody('Checking the last 48 hours for heart-rate samples…'),
      ];
    }

    final result = _verifyResult!;
    switch (result.status) {
      case HeartRateReadStatus.success:
        final latest = result.samples.reduce(
          (a, b) => a.at.isAfter(b.at) ? a : b,
        );
        return [
          const _SheetTitle('Connection verified'),
          const SizedBox(height: 12),
          _InfoCard(
            icon: Icons.check_circle_outline_rounded,
            text:
                'Connected · found ${result.samples.length} heart-rate '
                'sample${result.samples.length == 1 ? '' : 's'}',
          ),
          const SizedBox(height: 10),
          _SheetBody('Most recent source: ${friendlyHeartRateSource(latest)}'),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => _goTo(4),
            child: const Text('Continue'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _runVerification,
            child: const Text('Test again'),
          ),
        ];
      case HeartRateReadStatus.noData:
        return [
          const _SheetTitle('No heart rate found yet'),
          const SizedBox(height: 12),
          _SheetBody(
            provider == HealthProviderKind.appleHealth
                ? 'No heart rate was found yet. If you denied access, enable '
                      'it in Health → Sharing → Apps → PushUp Tracker. If you '
                      'use an Apple Watch, open the Health app to sync it.'
                : 'No heart rate was found yet. Check Health Connect → App '
                      'permissions → PushUp Tracker that Heart rate is '
                      'allowed. Your watch or strap must write heart rate to '
                      'Health Connect.',
          ),
          const SizedBox(height: 12),
          const _SheetBody(
            'A watch workout or chest strap produces dense data; a short '
            'workout without one may have sparse coverage.',
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => _goTo(4),
            child: const Text('Continue'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _runVerification,
            child: const Text('Test again'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _openSystemSettings,
            child: Text(provider.openSettingsLabel),
          ),
        ];
      case HeartRateReadStatus.permissionDenied:
        return [
          const _SheetTitle('Permission needed'),
          const SizedBox(height: 10),
          _SheetBody(_permissionDeniedCopy(provider)),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _openSystemSettings,
            icon: const Icon(Icons.settings_outlined),
            label: Text(provider.openSettingsLabel),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _runVerification,
            child: const Text('Test again'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _goTo(4), child: const Text('Continue')),
        ];
      case HeartRateReadStatus.deviceLocked:
        return [
          const _SheetTitle('Unlock your iPhone'),
          const SizedBox(height: 10),
          const _SheetBody(
            'Unlock your iPhone and try again to read heart-rate data.',
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _runVerification,
            child: const Text('Try again'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _goTo(4), child: const Text('Continue')),
        ];
      case HeartRateReadStatus.unavailable:
      case HeartRateReadStatus.error:
        return [
          const _SheetTitle('Could not test connection'),
          const SizedBox(height: 10),
          _SheetBody(
            result.message ?? 'The health platform is temporarily unavailable.',
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _runVerification, child: const Text('Retry')),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _goTo(4), child: const Text('Continue')),
        ];
    }
  }

  List<Widget> _buildPreferences(
    BuildContext context,
    HealthConnectionState? state,
    HealthProviderKind provider,
  ) {
    final enabled = ref.watch(healthEnabledProvider);
    final readHeartRate = ref.watch(healthReadHeartRateProvider);
    final writeWorkouts = ref.watch(healthWriteWorkoutsProvider);
    final backfillDays = ref.watch(healthBackfillDaysProvider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final canBackfill = enabled && readHeartRate && !_backfilling && !_clearing;

    return [
      const _SheetTitle('Heart-rate preferences'),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(Icons.favorite_outline_rounded, color: colors.primary),
        title: const Text('Read heart rate for workouts'),
        subtitle: const Text('Fetch heart rate for each completed workout'),
        value: readHeartRate,
        onChanged: _setReadHeartRate,
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(Icons.upload_rounded, color: colors.primary),
        title: Text(provider.writeToggleLabel),
        subtitle: Text(
          provider == HealthProviderKind.appleHealth
              ? 'Optional. Saves completed workouts as functional strength '
                    'training in Apple Health. Does not add heart-rate data.'
              : 'Optional. Saves completed workouts as strength training in '
                    'Health Connect. Does not add heart-rate data.',
        ),
        value: writeWorkouts,
        onChanged: _writeUpdating ? null : _setWriteWorkouts,
      ),
      if (_writeUpdating)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(),
        ),
      if (_inlineMessage != null) ...[
        const SizedBox(height: 8),
        _InfoCard(icon: Icons.info_outline_rounded, text: _inlineMessage!),
      ],
      const SizedBox(height: 12),
      if (!readHeartRate && !writeWorkouts)
        const _InfoCard(
          icon: Icons.info_outline_rounded,
          text:
              'Both heart-rate reading and workout saving are off. You can '
              'turn them back on here or turn off the integration below.',
        ),
      const SizedBox(height: 8),
      _SheetBody(
        'Past-workout sync checks your last $backfillDays days of completed '
        'workouts on this device.',
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: canBackfill ? _syncPastWorkouts : null,
        icon: _backfilling
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.sync_rounded, size: 18),
        label: const Text('Sync past workouts'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _clearing || _backfilling ? null : _clearImportedData,
        icon: _clearing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.delete_outline_rounded, size: 18),
        label: const Text('Clear imported heart rate data'),
      ),
      if (_backfilling) ...[
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            minHeight: 6,
            value: _backfillTotal > 0
                ? (_backfillDone / _backfillTotal).clamp(0.0, 1.0)
                : null,
          ),
        ),
        const SizedBox(height: 6),
        _SheetBody(
          _backfillTotal > 0
              ? 'Synced $_backfillDone of $_backfillTotal workouts'
              : 'Scanning recent workouts…',
        ),
      ] else if (_dataMessage != null) ...[
        const SizedBox(height: 10),
        _InfoCard(
          icon: Icons.check_circle_outline_rounded,
          text: _dataMessage!,
        ),
      ],
      const SizedBox(height: 16),
      FilledButton(
        onPressed: () {
          _triggerAutoSync();
          Navigator.of(context).pop();
        },
        child: const Text('Done'),
      ),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: _turnOffIntegration,
        icon: const Icon(Icons.power_settings_new_rounded, size: 18),
        label: const Text('Turn off health integration'),
      ),
    ];
  }
}

class _SheetTitle extends StatelessWidget {
  const _SheetTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: Theme.of(context).textTheme.titleLarge);
  }
}

class _SheetBody extends StatelessWidget {
  const _SheetBody(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        height: 1.45,
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(onPressed: onPressed, child: const Text('Back'));
  }
}
