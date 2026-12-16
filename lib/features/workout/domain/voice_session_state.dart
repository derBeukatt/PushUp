/// A recognized transcript returned by a [SpeechRecognitionService].
class VoiceTranscript {
  const VoiceTranscript({
    required this.text,
    required this.isFinal,
    this.confidence,
  });

  /// The recognized words, never logged or persisted outside the session.
  final String text;

  /// Whether the recognizer considers this the final result for the current
  /// utterance.
  final bool isFinal;

  /// Optional confidence in the range 0..1; `null` when the platform does not
  /// provide one.
  final double? confidence;

  @override
  String toString() =>
      'VoiceTranscript(text: $text, isFinal: $isFinal, '
      'confidence: $confidence)';
}

/// A speech-recognition locale installed on the device.
class VoiceLocale {
  const VoiceLocale({required this.localeId, required this.name});

  /// Platform locale id such as `en_US`.
  final String localeId;

  /// Human-readable, localized locale name supplied by the platform.
  final String name;
}

/// Result of initializing the speech-recognition service.
enum VoiceRecognitionAvailability {
  /// Recognition can be used.
  available,

  /// Microphone or speech-recognition permission was denied.
  permissionDenied,

  /// The device has no usable speech-recognition service.
  unsupported,

  /// Initialization failed for another reason.
  error,
}

/// Normalized listening status reported by the speech service.
enum VoiceRecognitionStatus { listening, notListening, done }

/// Normalized, platform-independent speech-recognition errors.
enum VoiceRecognitionError {
  permissionDenied,
  noMatch,
  speechTimeout,
  busy,
  network,
  languageNotSupported,
  audio,
  unavailable,
  unknown,
}

extension VoiceRecognitionErrorX on VoiceRecognitionError {
  /// Whether retrying automatically is unlikely to succeed without user
  /// action (permission, unsupported language/device).
  bool get isPermanent => switch (this) {
    VoiceRecognitionError.permissionDenied ||
    VoiceRecognitionError.unavailable ||
    VoiceRecognitionError.languageNotSupported => true,
    VoiceRecognitionError.noMatch ||
    VoiceRecognitionError.speechTimeout ||
    VoiceRecognitionError.busy ||
    VoiceRecognitionError.network ||
    VoiceRecognitionError.audio ||
    VoiceRecognitionError.unknown => false,
  };
}

/// High-level state of a voice-counting session.
enum VoiceSessionStatus {
  idle,
  initializing,
  listening,
  restarting,
  paused,
  permissionDenied,
  unavailable,
  error,
}

/// Immutable snapshot of the voice-counting pipeline for the workout UI.
class VoiceSessionState {
  const VoiceSessionState({
    required this.status,
    this.localeId,
    this.localeLabel,
    this.lastTranscript = '',
    this.lastSpokenNumber,
    this.errorMessage,
    this.onDevice = true,
    this.soundLevel = 0.0,
  });

  factory VoiceSessionState.idle() =>
      const VoiceSessionState(status: VoiceSessionStatus.idle);

  final VoiceSessionStatus status;

  /// Effective recognizer locale id, or `null` when using the device default.
  final String? localeId;

  /// Label for [localeId], shown in the voice stage.
  final String? localeLabel;

  /// Most recent transcript, kept for the "Heard: …" chip.
  final String lastTranscript;

  /// Most recent number parsed from the transcript, if any.
  final int? lastSpokenNumber;

  /// Human-readable error for the status/error bar.
  final String? errorMessage;

  /// Whether the session is currently preferring on-device recognition.
  final bool onDevice;

  /// Normalized input level (0..1) for the microphone animation.
  final double soundLevel;

  /// Whether the recognizer is actively listening or about to restart.
  bool get isListening =>
      status == VoiceSessionStatus.listening ||
      status == VoiceSessionStatus.restarting;

  /// Whether the microphone is unavailable for the current session.
  bool get isUnavailable =>
      status == VoiceSessionStatus.permissionDenied ||
      status == VoiceSessionStatus.unavailable ||
      status == VoiceSessionStatus.error;

  VoiceSessionState copyWith({
    VoiceSessionStatus? status,
    String? localeId,
    String? localeLabel,
    String? lastTranscript,
    int? lastSpokenNumber,
    String? errorMessage,
    bool? onDevice,
    double? soundLevel,
    bool clearLocale = false,
    bool clearLastSpokenNumber = false,
    bool clearError = false,
  }) {
    return VoiceSessionState(
      status: status ?? this.status,
      localeId: clearLocale ? null : (localeId ?? this.localeId),
      localeLabel: clearLocale ? null : (localeLabel ?? this.localeLabel),
      lastTranscript: lastTranscript ?? this.lastTranscript,
      lastSpokenNumber: clearLastSpokenNumber
          ? null
          : (lastSpokenNumber ?? this.lastSpokenNumber),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      onDevice: onDevice ?? this.onDevice,
      soundLevel: soundLevel ?? this.soundLevel,
    );
  }
}
