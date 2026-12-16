/// Languages with a supported spoken-number lexicon.
///
/// [automatic] resolves to one of the explicit languages from the device
/// locale. If the device language is not supported, recognition still works
/// when the speech recognizer returns digits and the parser falls back to
/// digits only.
enum VoiceLanguage {
  automatic('', 'Automatic', 'Automatic (device language)'),
  english('en', 'English', 'English'),
  german('de', 'Deutsch', 'German'),
  spanish('es', 'Español', 'Spanish'),
  french('fr', 'Français', 'French'),
  italian('it', 'Italiano', 'Italian'),
  portuguese('pt', 'Português', 'Portuguese'),
  dutch('nl', 'Nederlands', 'Dutch');

  const VoiceLanguage(this.languageCode, this.nativeLabel, this.englishLabel);

  /// ISO 639-1 language code, or an empty string for [automatic].
  final String languageCode;

  /// Label shown in the language picker and in the UI language chip.
  final String nativeLabel;

  /// English label used in descriptions and tests.
  final String englishLabel;

  /// Locale ids to try in order when matching the device's installed speech
  /// recognizer locales.
  List<String> get preferredLocaleIds => switch (this) {
    VoiceLanguage.automatic => const [],
    VoiceLanguage.english => const ['en_US', 'en_GB', 'en_AU', 'en_CA', 'en'],
    VoiceLanguage.german => const ['de_DE', 'de_AT', 'de_CH', 'de'],
    VoiceLanguage.spanish => const ['es_ES', 'es_MX', 'es_US', 'es'],
    VoiceLanguage.french => const ['fr_FR', 'fr_CA', 'fr_BE', 'fr'],
    VoiceLanguage.italian => const ['it_IT', 'it_CH', 'it'],
    VoiceLanguage.portuguese => const ['pt_BR', 'pt_PT', 'pt'],
    VoiceLanguage.dutch => const ['nl_NL', 'nl_BE', 'nl'],
  };

  /// A short label suitable for a compact status chip.
  String get shortLabel => this == VoiceLanguage.automatic
      ? 'Auto'
      : nativeLabel;
}

/// Resolves [selected] against the device language code.
///
/// Returns `null` when [selected] is [VoiceLanguage.automatic] and the device
/// language has no supported lexicon. Callers then use digits-only parsing.
VoiceLanguage? resolveVoiceLanguage(
  VoiceLanguage selected,
  String deviceLanguageCode,
) {
  if (selected != VoiceLanguage.automatic) return selected;
  final normalized = deviceLanguageCode.toLowerCase();
  for (final language in VoiceLanguage.values) {
    if (language == VoiceLanguage.automatic) continue;
    if (language.languageCode == normalized) return language;
  }
  return null;
}

/// Picks the best available locale id for [language] from [availableIds].
///
/// Matching is tried with the preferred ids first, then with a language-prefix
/// match (e.g. `en_IE` matches English). Returns `null` when nothing matches,
/// in which case the caller should fall back to the device default locale.
String? resolveVoiceLocaleId(VoiceLanguage language, List<String> availableIds) {
  if (language == VoiceLanguage.automatic) return null;
  final byId = {
    for (final id in availableIds) id.toLowerCase().replaceAll('-', '_'): id,
  };
  for (final preferred in language.preferredLocaleIds) {
    final match = byId[preferred.toLowerCase().replaceAll('-', '_')];
    if (match != null) return match;
  }
  final prefix = '${language.languageCode.toLowerCase()}_';
  for (final entry in byId.entries) {
    if (entry.key == language.languageCode.toLowerCase() ||
        entry.key.startsWith(prefix)) {
      return entry.value;
    }
  }
  return null;
}
