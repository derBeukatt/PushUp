import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/speech_recognition_service.dart';
import '../data/speech_recognition_service_stt.dart';

/// Speech-recognition abstraction used by voice rep counting.
///
/// Tests override this with [FakeSpeechRecognitionService].
final speechRecognitionServiceProvider = Provider<SpeechRecognitionService>(
  (ref) => SpeechToTextRecognitionService(),
);
