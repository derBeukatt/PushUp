import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/theme_mode_provider.dart';
import '../../../data/repositories/workout_repository_provider.dart';
import '../../../domain/models/enums.dart';
import '../../../domain/models/goal_targets.dart';
import '../../../domain/models/local_date.dart';
import '../../../domain/models/vacation_period.dart';
import '../../../domain/services/vacation_calendar.dart';
import '../../workout/domain/rep_counting_mode.dart';
import '../../workout/domain/rep_detector.dart';
import '../../workout/domain/voice_language.dart';
import '../../workout/domain/workout_rest_behavior.dart';
import 'settings_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final themeMode = ref.watch(themeModeProvider);
    final goalsAsync = ref.watch(goalsProvider);
    final vacationsAsync = ref.watch(vacationPeriodsProvider);
    final sensitivity = ref.watch(savedSensitivityProvider);
    final countingMode = ref.watch(savedRepCountingModeProvider);
    final restSeconds = ref.watch(savedRestSecondsProvider);
    final restBehavior = ref.watch(savedWorkoutRestBehaviorProvider);
    final haptics = ref.watch(hapticsEnabledProvider);
    final voiceLanguage = ref.watch(savedVoiceLanguageProvider);
    final voicePreferOnDevice = ref.watch(voicePreferOnDeviceProvider);
    final today = LocalDate.fromDateTime(DateTime.now());

    VacationPeriod? active;
    for (final p in vacationsAsync.value ?? const []) {
      if (p.covers(today)) {
        active = p;
        break;
      }
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text('Settings', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Tune goals, recovery and detection.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 24),
          _Section(
            title: 'Appearance',
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded, size: 18),
                    label: Text('System'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded, size: 18),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded, size: 18),
                    label: Text('Dark'),
                  ),
                ],
                selected: {themeMode},
                onSelectionChanged: (selection) async {
                  final mode = selection.first;
                  ref.read(themeModeProvider.notifier).setMode(mode);
                  await ref
                      .read(workoutRepositoryProvider)
                      .saveSetting(PrefKeys.themeMode, mode.name);
                },
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Section(
            title: 'Goal',
            child: goalsAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Could not load goal: $e'),
              ),
              data: (goals) => Column(
                children: [
                  _SettingTile(
                    icon: Icons.flag_rounded,
                    title: goals.isSet
                        ? '${goals.period!.label} goal'
                        : 'Set a goal',
                    subtitle: goals.isSet
                        ? '${goals.target} push-ups ${_periodHint(goals.period!)}'
                        : 'Choose daily, weekly, or monthly — one at a time',
                    trailing: _StatusPill(
                      label: goals.isSet ? '${goals.target}' : 'Not set',
                    ),
                    onTap: () => _editGoal(context, ref, goals),
                  ),
                  if (goals.isSet) ...[
                    const Divider(indent: 64),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () async {
                            await ref
                                .read(workoutRepositoryProvider)
                                .saveGoals(const GoalTargets.none());
                            if (context.mounted) {
                              _showMessage(context, 'Goal removed.');
                            }
                          },
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                          ),
                          label: const Text('Remove goal'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Section(
            title: 'Recovery',
            child: Column(
              children: [
                _SettingTile(
                  icon: active == null
                      ? Icons.flight_takeoff_rounded
                      : Icons.beach_access_rounded,
                  title: 'Vacation & sickness mode',
                  subtitle: active == null
                      ? 'Keep your streak safe while you are away'
                      : '${active.mode.name} until ${active.endDate?.isoDate ?? 'turned off'}',
                  trailing: _StatusPill(label: active == null ? 'Off' : 'On'),
                  onTap: () => _manageVacation(context, ref, active),
                ),
                if (active != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await ref
                            .read(workoutRepositoryProvider)
                            .endVacationPeriods(endDate: today);
                        if (context.mounted) {
                          _showMessage(
                            context,
                            'Vacation/sickness mode ended.',
                          );
                        }
                      },
                      icon: const Icon(Icons.stop_circle_outlined, size: 18),
                      label: const Text('End today'),
                    ),
                  ),
                if ((vacationsAsync.value ?? const []).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
                    child: Text(
                      '${vacationsAsync.value!.length} saved period(s)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          _Section(
            title: 'Workout',
            child: Column(
              children: [
                _SettingTile(
                  icon: _modeIcon(countingMode),
                  title: 'Rep counting mode',
                  subtitle: _modeDescription(countingMode),
                  trailing: _StatusPill(label: _modeLabel(countingMode)),
                  onTap: () => _editCountingMode(context, ref, countingMode),
                ),
                if (countingMode == RepCountingMode.voice) ...[
                  const Divider(indent: 64),
                  _SettingTile(
                    icon: Icons.translate_rounded,
                    title: 'Voice language',
                    subtitle: _voiceLanguageSubtitle(voiceLanguage),
                    trailing: _StatusPill(label: voiceLanguage.shortLabel),
                    onTap: () =>
                        _editVoiceLanguage(context, ref, voiceLanguage),
                  ),
                  SwitchListTile(
                    secondary: Icon(
                      Icons.mic_none_rounded,
                      color: colors.onSurfaceVariant,
                    ),
                    title: Text(
                      'Prefer on-device recognition',
                      style: theme.textTheme.titleSmall,
                    ),
                    subtitle: Text(
                      'Keeps audio on device when the language is downloaded; '
                      'otherwise the system service may use the network.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    value: voicePreferOnDevice,
                    onChanged: (value) async {
                      ref
                          .read(voicePreferOnDeviceProvider.notifier)
                          .set(value);
                      await ref
                          .read(workoutRepositoryProvider)
                          .saveSetting(
                            PrefKeys.voicePreferOnDevice,
                            value.toString(),
                          );
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
                    child: Text(
                      'Audio is never recorded or stored. The system speech '
                      'service converts speech to text.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
                const Divider(indent: 64),
                _SettingTile(
                  icon: Icons.timer_outlined,
                  title: 'Rest timer',
                  subtitle: 'Default pause during a workout',
                  trailing: _StatusPill(label: _formatSeconds(restSeconds)),
                  onTap: () => _editRestSeconds(context, ref, restSeconds),
                ),
                const Divider(indent: 64),
                _SettingTile(
                  icon: Icons.hourglass_bottom_rounded,
                  title: 'Workout time during rest',
                  subtitle: restBehavior == WorkoutRestBehavior.keepRunning
                      ? 'Default — workout time keeps running during rest'
                      : 'Pause — workout time pauses during rest',
                  trailing: _StatusPill(
                    label: restBehavior == WorkoutRestBehavior.keepRunning
                        ? 'Default'
                        : 'Pause',
                  ),
                  onTap: () =>
                      _editWorkoutRestBehavior(context, ref, restBehavior),
                ),
                const Divider(indent: 64),
                _SettingTile(
                  icon: Icons.tune_rounded,
                  title: 'Detection sensitivity',
                  subtitle: 'How strictly a rep is recognized',
                  trailing: _StatusPill(label: sensitivity.name),
                  onTap: () => _editSensitivity(context, ref, sensitivity),
                ),
                const Divider(indent: 64),
                SwitchListTile(
                  secondary: Icon(
                    Icons.vibration_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                  title: Text(
                    'Haptics on timer finish',
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    'Subtle alert when a rest timer completes',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  value: haptics,
                  onChanged: (value) async {
                    ref.read(hapticsEnabledProvider.notifier).set(value);
                    await ref
                        .read(workoutRepositoryProvider)
                        .saveSetting(PrefKeys.haptics, value.toString());
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const _Section(
            title: 'About',
            child: _SettingTile(
              icon: Icons.info_outline_rounded,
              title: 'PushUp Tracker',
              subtitle:
                  'Camera detection and voice counting, built locally. '
                  'Audio is never recorded or stored.',
              trailing: _StatusPill(label: 'v1.0.0'),
            ),
          ),
        ],
      ),
    );
  }

  static String _formatSeconds(int seconds) {
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
        '${(seconds % 60).toString().padLeft(2, '0')}';
  }

  static String _periodHint(GoalPeriod period) => switch (period) {
    GoalPeriod.daily => 'per day',
    GoalPeriod.weekly => 'per week',
    GoalPeriod.monthly => 'per month',
  };

  static Future<void> _editGoal(
    BuildContext context,
    WidgetRef ref,
    GoalTargets goals,
  ) async {
    var period = goals.period ?? GoalPeriod.daily;
    final controller = TextEditingController(
      text: goals.target?.toString() ?? '',
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Set your goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Choose one goal type. Only the active goal is tracked.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              SegmentedButton<GoalPeriod>(
                segments: const [
                  ButtonSegment(value: GoalPeriod.daily, label: Text('Daily')),
                  ButtonSegment(
                    value: GoalPeriod.weekly,
                    label: Text('Weekly'),
                  ),
                  ButtonSegment(
                    value: GoalPeriod.monthly,
                    label: Text('Monthly'),
                  ),
                ],
                selected: {period},
                onSelectionChanged: (v) => setState(() => period = v.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Push-ups ${_periodHint(period)}',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !context.mounted) return;

    final value = int.tryParse(controller.text.trim());
    if (value == null || value < 1) {
      _showMessage(context, 'Enter a goal of at least 1.');
      return;
    }
    await ref
        .read(workoutRepositoryProvider)
        .saveGoals(GoalTargets(period: period, target: value));
    if (context.mounted) _showMessage(context, '${period.label} goal saved.');
  }

  static IconData _modeIcon(RepCountingMode mode) => switch (mode) {
    RepCountingMode.auto => Icons.videocam_outlined,
    RepCountingMode.voice => Icons.mic_none_rounded,
    RepCountingMode.manual => Icons.touch_app_outlined,
  };

  static String _modeLabel(RepCountingMode mode) => switch (mode) {
    RepCountingMode.auto => 'Auto',
    RepCountingMode.voice => 'Voice',
    RepCountingMode.manual => 'Manual',
  };

  static String _modeDescription(RepCountingMode mode) => switch (mode) {
    RepCountingMode.auto =>
      'Automatic camera detection plus manual correction',
    RepCountingMode.voice => 'Count reps out loud — microphone only',
    RepCountingMode.manual =>
      'Manual only — camera and detection are disabled',
  };

  static String _voiceLanguageSubtitle(VoiceLanguage selected) {
    if (selected != VoiceLanguage.automatic) return selected.nativeLabel;
    final deviceLanguage = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode;
    final resolved = resolveVoiceLanguage(selected, deviceLanguage);
    return resolved == null
        ? 'Automatic — device language (digits only)'
        : 'Automatic — ${resolved.englishLabel}';
  }

  static Future<void> _editCountingMode(
    BuildContext context,
    WidgetRef ref,
    RepCountingMode current,
  ) async {
    final next = await showDialog<RepCountingMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Rep counting mode'),
        children: [
          for (final option in RepCountingMode.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Row(
                children: [
                  Icon(
                    option == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_modeLabel(option)),
                        const SizedBox(height: 2),
                        Text(
                          _modeDescription(option),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (next == null || next == current || !context.mounted) return;

    if (next == RepCountingMode.voice && !ref.read(voiceIntroSeenProvider)) {
      final acknowledged = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          title: const Text('Voice counting'),
          content: const Text(
            'Voice counting uses your microphone. Say each rep number out '
            'loud. The system speech service converts it to text; the app '
            'never records or stores audio. On-device recognition is used '
            'when available.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Got it'),
            ),
          ],
        ),
      );
      if (acknowledged != true || !context.mounted) return;
      ref.read(voiceIntroSeenProvider.notifier).set(true);
      await ref
          .read(workoutRepositoryProvider)
          .saveSetting(PrefKeys.voiceIntroSeen, 'true');
    }

    ref.read(savedRepCountingModeProvider.notifier).set(next);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.repCountingMode, next.name);
    if (context.mounted) {
      _showMessage(context, 'Rep counting set to ${_modeLabel(next)}.');
    }
  }

  static Future<void> _editVoiceLanguage(
    BuildContext context,
    WidgetRef ref,
    VoiceLanguage current,
  ) async {
    final next = await showDialog<VoiceLanguage>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Voice language'),
        children: [
          for (final option in VoiceLanguage.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Row(
                children: [
                  Icon(
                    option == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(option.nativeLabel),
                        const SizedBox(height: 2),
                        Text(
                          option.englishLabel,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            child: Text(
              'Number words are supported in English, German, Spanish, '
              'French, Italian, Portuguese and Dutch. Other languages work '
              'when the recognizer returns digits.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
    if (next == null || next == current || !context.mounted) return;

    ref.read(savedVoiceLanguageProvider.notifier).set(next);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.voiceLanguage, next.name);
    if (context.mounted) {
      _showMessage(context, 'Voice language set to ${next.nativeLabel}.');
    }
  }

  static Future<void> _editWorkoutRestBehavior(
    BuildContext context,
    WidgetRef ref,
    WorkoutRestBehavior current,
  ) async {
    final next = await showDialog<WorkoutRestBehavior>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Workout time during rest'),
        children: [
          for (final option in WorkoutRestBehavior.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Row(
                children: [
                  Icon(
                    option == current
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          option == WorkoutRestBehavior.keepRunning
                              ? 'Default'
                              : 'Pause',
                        ),
                        const SizedBox(height: 2),
                        Text(
                          option == WorkoutRestBehavior.keepRunning
                              ? 'Workout time keeps running during rest.'
                              : 'Workout time pauses while resting.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (next == null || next == current || !context.mounted) return;
    ref.read(savedWorkoutRestBehaviorProvider.notifier).set(next);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.workoutRestBehavior, next.name);
    if (context.mounted) {
      _showMessage(
        context,
        'Workout time during rest set to '
        '${next == WorkoutRestBehavior.keepRunning ? 'Default' : 'Pause'}.',
      );
    }
  }

  static Future<void> _editRestSeconds(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final controller = TextEditingController(text: '$current');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rest timer'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Seconds (minimum 15)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || !context.mounted) return;
    final value = int.tryParse(controller.text.trim()) ?? 0;
    if (value < 15) {
      _showMessage(context, 'Rest timer must be at least 15 seconds.');
      return;
    }
    ref.read(savedRestSecondsProvider.notifier).set(value);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.restSeconds, '$value');
    if (context.mounted) _showMessage(context, 'Rest timer updated.');
  }

  static Future<void> _editSensitivity(
    BuildContext context,
    WidgetRef ref,
    RepSensitivity current,
  ) async {
    final next = await showDialog<RepSensitivity>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Detection sensitivity'),
        children: [
          for (final option in RepSensitivity.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Text(option.name.toUpperCase()),
            ),
        ],
      ),
    );
    if (next == null || !context.mounted) return;
    ref.read(savedSensitivityProvider.notifier).set(next);
    await ref
        .read(workoutRepositoryProvider)
        .saveSetting(PrefKeys.sensitivity, next.name);
    if (context.mounted) {
      _showMessage(context, 'Sensitivity set to ${next.name}.');
    }
  }

  static Future<void> _manageVacation(
    BuildContext context,
    WidgetRef ref,
    VacationPeriod? current,
  ) async {
    final today = LocalDate.fromDateTime(DateTime.now());
    final startController = TextEditingController(text: today.isoDate);
    final endController = TextEditingController();
    var mode = VacationMode.vacation;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Vacation & sickness mode'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<VacationMode>(
                segments: const [
                  ButtonSegment(
                    value: VacationMode.vacation,
                    icon: Icon(Icons.beach_access_rounded),
                    label: Text('Vacation'),
                  ),
                  ButtonSegment(
                    value: VacationMode.sickness,
                    icon: Icon(Icons.sick_rounded),
                    label: Text('Sickness'),
                  ),
                ],
                selected: {mode},
                onSelectionChanged: (v) => setState(() => mode = v.first),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: startController,
                decoration: const InputDecoration(
                  labelText: 'Start date (YYYY-MM-DD)',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: endController,
                decoration: const InputDecoration(
                  labelText: 'End date (blank = until turned off)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !context.mounted) return;

    try {
      final start = LocalDate.parse(startController.text.trim());
      final end = endController.text.trim().isEmpty
          ? null
          : LocalDate.parse(endController.text.trim());
      await ref
          .read(workoutRepositoryProvider)
          .addVacationPeriod(
            VacationPeriod(startDate: start, endDate: end, mode: mode),
          );
      if (context.mounted) _showMessage(context, 'Recovery period saved.');
    } on VacationPeriodConflict catch (_) {
      if (context.mounted) {
        _showMessage(context, 'That range conflicts with another mode.');
      }
    } on FormatException catch (_) {
      if (context.mounted) _showMessage(context, 'Use YYYY-MM-DD dates.');
    }
  }

  static void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
        ),
        Card(child: child),
      ],
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 20, color: colors.onSurfaceVariant),
      ),
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: Text(
        subtitle,
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
      trailing: trailing,
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
