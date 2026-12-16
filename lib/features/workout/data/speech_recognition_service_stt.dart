import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../domain/voice_session_state.dart';
import 'speech_recognition_service.dart';

/// Production speech-recognition service backed by the platform recognizers
/// through [`speech_to_text`].
///
/// The plugin is used for short utterances and restarted by the session loop.
/// No audio or transcript is stored by this class.
class SpeechToTextRecognitionService implements SpeechRecognitionService {
  SpeechToTextRecognitionService({SpeechToText? speech})
    : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;

  bool _initialized = false;
  bool _listening = false;
  bool _onDeviceFallbackUsed = false;

  VoiceRecognitionStatusCallback? _onStatus;
  VoiceRecognitionErrorCallback? _onError;

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isListening => _listening;

  @override
  Future<VoiceRecognitionAvailability> initialize() async {
    if (_initialized) return VoiceRecognitionAvailability.available;
    try {
      final available = await _speech.initialize(
        onError: _handleError,
        onStatus: _handleStatus,
        debugLogging: kDebugMode,
      );
      if (!available) {
        final permissionDenied = await _permissionWasDenied();
        return permissionDenied
            ? VoiceRecognitionAvailability.permissionDenied
            : VoiceRecognitionAvailability.unsupported;
      }
      _initialized = true;
      return VoiceRecognitionAvailability.available;
    } catch (_) {
      return VoiceRecognitionAvailability.error;
    }
  }

  @override
  Future<List<VoiceLocale>> availableLocales() async {
    if (!_initialized) return const [];
    try {
      final locales = await _speech.locales();
      return [
        for (final locale in locales)
          VoiceLocale(localeId: locale.localeId, name: locale.name),
      ];
    } catch (_) {
      return const [];
    }
  }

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
    _onStatus = onStatus;
    _onError = onError;

    if (!_initialized) {
      final availability = await initialize();
      if (availability != VoiceRecognitionAvailability.available) {
        onError(
          availability == VoiceRecognitionAvailability.permissionDenied
              ? VoiceRecognitionError.permissionDenied
              : VoiceRecognitionError.unavailable,
        );
        return;
      }
    }

    final useOnDevice = preferOnDevice && !_onDeviceFallbackUsed;
    final effectivePauseFor = pauseFor ?? const Duration(milliseconds: 500);
    final effectiveListenFor = listenFor ?? const Duration(seconds: 3);
    final started = await _tryListen(
      localeId: localeId,
      onDevice: useOnDevice,
      onTranscript: onTranscript,
      onSoundLevel: onSoundLevel,
      onStatus: onStatus,
      onError: onError,
      pauseFor: effectivePauseFor,
      listenFor: effectiveListenFor,
    );
    if (started) {
      _listening = true;
      return;
    }

    // On-device recognition can be unavailable when the language pack is not
    // downloaded. Retry once with the system service and remember the fallback.
    if (useOnDevice) {
      _onDeviceFallbackUsed = true;
      final fallbackStarted = await _tryListen(
        localeId: localeId,
        onDevice: false,
        onTranscript: onTranscript,
        onSoundLevel: onSoundLevel,
        onStatus: onStatus,
        onError: onError,
        pauseFor: effectivePauseFor,
        listenFor: effectiveListenFor,
      );
      _listening = fallbackStarted;
    }
  }

  Future<bool> _tryListen({
    required String? localeId,
    required bool onDevice,
    required VoiceTranscriptCallback onTranscript,
    required VoiceSoundLevelCallback onSoundLevel,
    required VoiceRecognitionStatusCallback onStatus,
    required VoiceRecognitionErrorCallback onError,
    Duration? pauseFor,
    Duration? listenFor,
  }) async {
    try {
      await _speech.listen(
        onResult: (result) => _handleResult(result, onTranscript),
        onSoundLevelChange: onSoundLevel,
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          partialResults: true,
          cancelOnError: false,
          onDevice: onDevice,
          listenMode: ListenMode.confirmation,
          pauseFor: pauseFor ?? const Duration(milliseconds: 400),
          listenFor: const Duration(seconds: 45),
          contextualPhrases: const [
            'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven',
            'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen',
            'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen',
            'nineteen', 'twenty', 'thirty', 'forty', 'fifty', 'sixty',
            'seventy', 'eighty', 'ninety', 'hundred',
          ],
        ),
      );
      return true;
    } on SpeechToTextNotInitializedException {
      onError(VoiceRecognitionError.unavailable);
      return false;
    } on ListenFailedException catch (error) {
      onError(_normalizeError(error.message));
      return false;
    } catch (_) {
      onError(VoiceRecognitionError.unknown);
      return false;
    }
  }

  @override
  Future<void> updateTiming({
    required Duration pauseFor,
    required Duration listenFor,
  }) async {
    if (!_listening) return;
    try {
      _speech.changePauseFor(pauseFor);
    } catch (_) {
      // Best effort; the next listen session will use the full timing pair.
    }
  }

  @override
  Future<void> stop() async {
    _listening = false;
    try {
      await _speech.stop();
    } catch (_) {
      // Best effort; the recognizer may already have stopped.
    }
  }

  @override
  Future<void> cancel() async {
    _listening = false;
    try {
      await _speech.cancel();
    } catch (_) {
      // Best effort; the recognizer may already have stopped.
    }
  }

  void _handleResult(
    SpeechRecognitionResult result,
    VoiceTranscriptCallback onTranscript,
  ) {
    onTranscript(
      VoiceTranscript(
        text: result.recognizedWords,
        isFinal: result.finalResult,
        confidence: result.hasConfidenceRating ? result.confidence : null,
      ),
    );
  }

  void _handleStatus(String status) {
    final normalized = switch (status) {
      SpeechToText.listeningStatus => VoiceRecognitionStatus.listening,
      SpeechToText.doneStatus => VoiceRecognitionStatus.done,
      _ => VoiceRecognitionStatus.notListening,
    };
    _listening = normalized == VoiceRecognitionStatus.listening;
    _onStatus?.call(normalized);
  }

  void _handleError(SpeechRecognitionError error) {
    _listening = false;
    _onError?.call(_normalizeError(error.errorMsg));
  }

  Future<bool> _permissionWasDenied() async {
    try {
      return !await _speech.hasPermission;
    } catch (_) {
      return false;
    }
  }

  static VoiceRecognitionError _normalizeError(String? raw) {
    final message = (raw ?? '').toLowerCase();
    if (message.contains('permission')) {
      return VoiceRecognitionError.permissionDenied;
    }
    if (message.contains('no_match')) {
      return VoiceRecognitionError.noMatch;
    }
    if (message.contains('speech_timeout')) {
      return VoiceRecognitionError.speechTimeout;
    }
    if (message.contains('busy')) {
      return VoiceRecognitionError.busy;
    }
    if (message.contains('network') ||
        message.contains('too_many_requests') ||
        message.contains('server')) {
      return VoiceRecognitionError.network;
    }
    if (message.contains('language')) {
      return VoiceRecognitionError.languageNotSupported;
    }
    if (message.contains('audio')) {
      return VoiceRecognitionError.audio;
    }
    if (message.contains('client') ||
        message.contains('disabled') ||
        message.contains('retry')) {
      return VoiceRecognitionError.unavailable;
    }
    return VoiceRecognitionError.unknown;
  }
}
