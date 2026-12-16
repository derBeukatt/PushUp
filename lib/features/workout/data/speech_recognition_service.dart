import '../domain/voice_session_state.dart';

typedef VoiceTranscriptCallback = void Function(VoiceTranscript transcript);
typedef VoiceSoundLevelCallback = void Function(double level);
typedef VoiceRecognitionStatusCallback =
    void Function(VoiceRecognitionStatus status);
typedef VoiceRecognitionErrorCallback =
    void Function(VoiceRecognitionError error);

/// Platform-independent microphone/speech-recognition abstraction.
///
/// Implementations must never persist or log audio or transcripts. All plugin
/// types are normalized into the value objects in `voice_session_state.dart`
/// so the session logic and UI stay fully testable without platform channels.
abstract class SpeechRecognitionService {
  /// Initialize the recognizer once per app process.
  Future<VoiceRecognitionAvailability> initialize();

  /// Whether [initialize] completed successfully.
  bool get isInitialized;

  /// Locales installed on the device and usable for recognition.
  Future<List<VoiceLocale>> availableLocales();

  /// Start one listening session.
  ///
  /// [localeId] may be `null` to use the device default. When [preferOnDevice]
  /// is true the implementation should keep audio on the device when possible
  /// and may fall back to the system service otherwise.
  Future<void> start({
    required String? localeId,
    required bool preferOnDevice,
    Duration? pauseFor,
    Duration? listenFor,
    required VoiceTranscriptCallback onTranscript,
    required VoiceSoundLevelCallback onSoundLevel,
    required VoiceRecognitionStatusCallback onStatus,
    required VoiceRecognitionErrorCallback onError,
  });

  /// Retune the active listen session for a newly expected rep number.
  Future<void> updateTiming({
    required Duration pauseFor,
    required Duration listenFor,
  });

  /// Stop listening and let the recognizer deliver a final result.
  Future<void> stop();

  /// Stop listening without waiting for a final result.
  Future<void> cancel();

  /// Whether a listen session is currently active.
  bool get isListening;
}

/// Controllable in-memory fake for tests and previews.
class FakeSpeechRecognitionService implements SpeechRecognitionService {
  FakeSpeechRecognitionService({
    this.availability = VoiceRecognitionAvailability.available,
    List<VoiceLocale>? availableLocales,
    this.initializeError,
    this.startError,
  }) : _availableLocales = availableLocales ?? const [];

  final VoiceRecognitionAvailability availability;
  final List<VoiceLocale> _availableLocales;

  /// When set, [initialize] throws this instead of returning [availability].
  final Object? initializeError;

  /// When set, [start] throws this instead of listening.
  final Object? startError;

  int initializeCalls = 0;
  int startCalls = 0;
  int stopCalls = 0;
  int cancelCalls = 0;
  String? lastLocaleId;
  bool? lastPreferOnDevice;
  Duration? lastPauseFor;
  Duration? lastListenFor;
  int updateTimingCalls = 0;

  bool _initialized = false;
  bool _listening = false;

  VoiceTranscriptCallback? _onTranscript;
  VoiceSoundLevelCallback? _onSoundLevel;
  VoiceRecognitionStatusCallback? _onStatus;
  VoiceRecognitionErrorCallback? _onError;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isListening => _listening;

  @override
  Future<VoiceRecognitionAvailability> initialize() async {
    initializeCalls++;
    final error = initializeError;
    if (error != null) throw error;
    _initialized = availability == VoiceRecognitionAvailability.available;
    return availability;
  }

  @override
  Future<List<VoiceLocale>> availableLocales() async => _availableLocales;

  @override
  Future<void> start({
    required String? localeId,
    required bool preferOnDevice,
    Duration? pauseFor,
    Duration? listenFor,
    required VoiceTranscriptCallback onTranscript,
    required VoiceSoundLevelCallback onSoundLevel,
    required VoiceRecognitionStatusCallback onStatus,
    required VoiceRecognitionErrorCallback onError,
  }) async {
    startCalls++;
    lastLocaleId = localeId;
    lastPreferOnDevice = preferOnDevice;
    lastPauseFor = pauseFor;
    lastListenFor = listenFor;
    _onTranscript = onTranscript;
    _onSoundLevel = onSoundLevel;
    _onStatus = onStatus;
    _onError = onError;
    final error = startError;
    if (error != null) throw error;
    _listening = true;
    onStatus(VoiceRecognitionStatus.listening);
  }

  @override
  Future<void> updateTiming({
    required Duration pauseFor,
    required Duration listenFor,
  }) async {
    updateTimingCalls++;
    lastPauseFor = pauseFor;
    lastListenFor = listenFor;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _listening = false;
    _onStatus?.call(VoiceRecognitionStatus.notListening);
  }

  @override
  Future<void> cancel() async {
    cancelCalls++;
    _listening = false;
  }

  /// Simulate a recognition result.
  void emitTranscript(VoiceTranscript transcript) {
    _onTranscript?.call(transcript);
  }

  /// Simulate a microphone input-level update.
  void emitSoundLevel(double level) {
    _onSoundLevel?.call(level);
  }

  /// Simulate a status update.
  void emitStatus(VoiceRecognitionStatus status) {
    _listening = status == VoiceRecognitionStatus.listening;
    _onStatus?.call(status);
  }

  /// Simulate a recognition error.
  void emitError(VoiceRecognitionError error) {
    _listening = false;
    _onError?.call(error);
  }
}
