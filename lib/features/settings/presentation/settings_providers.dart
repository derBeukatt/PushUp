import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/theme_mode_provider.dart';
import '../../../data/repositories/workout_repository_provider.dart';
import '../../workout/domain/rep_counting_mode.dart';
import '../../workout/domain/rep_detector.dart';
import '../../workout/domain/voice_language.dart';
import '../../workout/domain/workout_rest_behavior.dart';

/// Preference keys stored in Drift `app_settings`.
abstract final class PrefKeys {
  static const themeMode = 'theme_mode';
  static const sensitivity = 'detection_sensitivity';
  static const repCountingMode = 'rep_counting_mode';
  static const workoutRestBehavior = 'workout_rest_behavior';
  static const restSeconds = 'rest_seconds';
  static const haptics = 'haptics_enabled';
  static const voiceLanguage = 'voice_language';
  static const voicePreferOnDevice = 'voice_prefer_on_device';
  static const voiceIntroSeen = 'voice_intro_seen';

  static const defaultRestSeconds = 60;
  static const defaultHaptics = true;
  static const defaultVoiceLanguage = VoiceLanguage.automatic;
  static const defaultVoicePreferOnDevice = true;
  static const defaultVoiceIntroSeen = false;
}

/// Loads persisted preferences once and applies them to the in-memory
/// session-only providers. Called from the bootstrap provider.
final settingsBootstrapProvider = FutureProvider<void>((ref) async {
  final repo = ref.watch(workoutRepositoryProvider);

  final theme = await repo.getSetting(PrefKeys.themeMode);
  if (theme != null) {
    ref.read(themeModeProvider.notifier).setMode(parseThemeMode(theme));
  }

  final sensitivity = await repo.getSetting(PrefKeys.sensitivity);
  if (sensitivity != null) {
    ref
        .read(savedSensitivityProvider.notifier)
        .set(parseSensitivity(sensitivity));
  }

  final countingMode = await repo.getSetting(PrefKeys.repCountingMode);
  if (countingMode != null) {
    ref
        .read(savedRepCountingModeProvider.notifier)
        .set(parseRepCountingMode(countingMode));
  }

  final restBehavior = await repo.getSetting(PrefKeys.workoutRestBehavior);
  if (restBehavior != null) {
    ref
        .read(savedWorkoutRestBehaviorProvider.notifier)
        .set(parseWorkoutRestBehavior(restBehavior));
  }

  final rest = await repo.getSetting(PrefKeys.restSeconds);
  if (rest != null) {
    ref.read(savedRestSecondsProvider.notifier).set(parseRestSeconds(rest));
  }

  final haptics = await repo.getSetting(PrefKeys.haptics);
  if (haptics != null) {
    ref.read(hapticsEnabledProvider.notifier).set(haptics == 'true');
  }

  final voiceLanguage = await repo.getSetting(PrefKeys.voiceLanguage);
  if (voiceLanguage != null) {
    ref
        .read(savedVoiceLanguageProvider.notifier)
        .set(parseVoiceLanguage(voiceLanguage));
  }

  final voiceOnDevice = await repo.getSetting(PrefKeys.voicePreferOnDevice);
  if (voiceOnDevice != null) {
    ref
        .read(voicePreferOnDeviceProvider.notifier)
        .set(voiceOnDevice == 'true');
  }

  final voiceIntroSeen = await repo.getSetting(PrefKeys.voiceIntroSeen);
  if (voiceIntroSeen != null) {
    ref
        .read(voiceIntroSeenProvider.notifier)
        .set(voiceIntroSeen == 'true');
  }
});

/// Persisted sensitivity selection. Applied to new sessions.
final savedSensitivityProvider =
    NotifierProvider<SavedValueNotifier<RepSensitivity>, RepSensitivity>(
      () => SavedValueNotifier<RepSensitivity>(RepSensitivity.normal),
    );

/// Persisted rep-counting mode. Applied to new sessions.
final savedRepCountingModeProvider =
    NotifierProvider<SavedValueNotifier<RepCountingMode>, RepCountingMode>(
      () => SavedValueNotifier<RepCountingMode>(RepCountingMode.auto),
    );

/// Persisted workout/rest timer behavior. Applied when the rest timer starts.
final savedWorkoutRestBehaviorProvider =
    NotifierProvider<
      SavedValueNotifier<WorkoutRestBehavior>,
      WorkoutRestBehavior
    >(
      () => SavedValueNotifier<WorkoutRestBehavior>(
        WorkoutRestBehavior.keepRunning,
      ),
    );

/// Persisted rest-timer duration (seconds, >= 15).
final savedRestSecondsProvider = NotifierProvider<SavedValueNotifier<int>, int>(
  () => SavedValueNotifier<int>(PrefKeys.defaultRestSeconds),
);

/// Haptics/alert preference for timer completion.
final hapticsEnabledProvider = NotifierProvider<SavedValueNotifier<bool>, bool>(
  () => SavedValueNotifier<bool>(PrefKeys.defaultHaptics),
);

/// Persisted spoken-number language for voice counting.
final savedVoiceLanguageProvider =
    NotifierProvider<SavedValueNotifier<VoiceLanguage>, VoiceLanguage>(
      () => SavedValueNotifier<VoiceLanguage>(PrefKeys.defaultVoiceLanguage),
    );

/// Whether voice counting should prefer on-device speech recognition.
final voicePreferOnDeviceProvider =
    NotifierProvider<SavedValueNotifier<bool>, bool>(
      () => SavedValueNotifier<bool>(PrefKeys.defaultVoicePreferOnDevice),
    );

/// Whether the first-use voice privacy intro has been shown.
final voiceIntroSeenProvider = NotifierProvider<SavedValueNotifier<bool>, bool>(
  () => SavedValueNotifier<bool>(PrefKeys.defaultVoiceIntroSeen),
);

class SavedValueNotifier<T> extends Notifier<T> {
  SavedValueNotifier(this._initial);
  final T _initial;

  @override
  T build() => _initial;

  void set(T value) => state = value;
}

RepSensitivity parseSensitivity(String value) {
  return RepSensitivity.values.firstWhere(
    (s) => s.name == value,
    orElse: () => RepSensitivity.normal,
  );
}

RepCountingMode parseRepCountingMode(String value) {
  return RepCountingMode.values.firstWhere(
    (m) => m.name == value,
    orElse: () => RepCountingMode.auto,
  );
}

VoiceLanguage parseVoiceLanguage(String value) {
  return VoiceLanguage.values.firstWhere(
    (l) => l.name == value,
    orElse: () => VoiceLanguage.automatic,
  );
}

WorkoutRestBehavior parseWorkoutRestBehavior(String value) {
  return WorkoutRestBehavior.values.firstWhere(
    (b) => b.name == value,
    orElse: () => WorkoutRestBehavior.keepRunning,
  );
}

ThemeMode parseThemeMode(String value) {
  return ThemeMode.values.firstWhere(
    (m) => m.name == value,
    orElse: () => ThemeMode.system,
  );
}

int parseRestSeconds(String value) {
  final seconds = int.tryParse(value) ?? PrefKeys.defaultRestSeconds;
  return seconds >= 15 ? seconds : PrefKeys.defaultRestSeconds;
}
