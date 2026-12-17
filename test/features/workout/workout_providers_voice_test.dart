import 'package:camera/camera.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/data/db/app_database.dart';
import 'package:pushup_tracker/data/db/database_provider.dart';
import 'package:pushup_tracker/data/repositories/workout_repository_provider.dart';
import 'package:pushup_tracker/features/settings/presentation/settings_providers.dart';
import 'package:pushup_tracker/features/workout/data/camera_service.dart';
import 'package:pushup_tracker/features/workout/data/face_detector_service.dart';
import 'package:pushup_tracker/features/workout/data/face_model.dart';
import 'package:pushup_tracker/features/workout/data/speech_recognition_service.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/domain/voice_language.dart';
import 'package:pushup_tracker/features/workout/domain/voice_session_state.dart';
import 'package:pushup_tracker/features/workout/domain/workout_rest_behavior.dart';
import 'package:pushup_tracker/features/workout/presentation/voice_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_providers.dart';

class _FakeCameraService implements CameraService {
  int initializeCalls = 0;

  @override
  Future<List<CameraDescription>> get availableCameras async => const [];

  @override
  bool get isInitialized => false;

  @override
  CameraController? get controller => null;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  Future<void> dispose() async {}

  @override
  Stream<CameraImage> get frameStream => const Stream.empty();

  @override
  Future<void> switchCamera() async {}

  @override
  void setPaused(bool paused) {}
}

class _FakeFaceDetectorService implements FaceDetectorService {
  int initializeCalls = 0;

  @override
  Future<void> initialize() async {
    initializeCalls++;
  }

  @override
  void configureForCamera(CameraDescription camera) {}

  @override
  Future<void> dispose() async {}

  @override
  Future<List<Face>> detect(CameraImage image) async => [];
}

void main() {
  late _FakeCameraService camera;
  late _FakeFaceDetectorService faceDetector;
  late FakeSpeechRecognitionService speech;
  late AppDatabase database;

  ProviderContainer createContainer({
    VoiceRecognitionAvailability availability =
        VoiceRecognitionAvailability.available,
  }) {
    speech = FakeSpeechRecognitionService(
      availability: availability,
      availableLocales: const [
        VoiceLocale(localeId: 'en_US', name: 'English (United States)'),
      ],
    );
    camera = _FakeCameraService();
    faceDetector = _FakeFaceDetectorService();
    database = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(database.close);
    return ProviderContainer(
      overrides: [
        savedRepCountingModeProvider.overrideWith(
          () => SavedValueNotifier<RepCountingMode>(RepCountingMode.voice),
        ),
        savedVoiceLanguageProvider.overrideWith(
          () => SavedValueNotifier<VoiceLanguage>(VoiceLanguage.english),
        ),
        voicePreferOnDeviceProvider.overrideWith(
          () => SavedValueNotifier<bool>(false),
        ),
        savedWorkoutRestBehaviorProvider.overrideWith(
          () => SavedValueNotifier<WorkoutRestBehavior>(
            WorkoutRestBehavior.keepRunning,
          ),
        ),
        hapticsEnabledProvider.overrideWith(
          () => SavedValueNotifier<bool>(false),
        ),
        speechRecognitionServiceProvider.overrideWithValue(speech),
        cameraServiceProvider.overrideWithValue(camera),
        faceDetectorServiceProvider.overrideWithValue(faceDetector),
        databaseProvider.overrideWithValue(database),
      ],
    );
  }

  Future<ProviderContainer> startVoice({
    VoiceRecognitionAvailability availability =
        VoiceRecognitionAvailability.available,
  }) async {
    final container = createContainer(availability: availability);
    await container.read(repDetectorProvider.notifier).startSession();
    return container;
  }

  test('voice starts without camera or face detection', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    final state = container.read(repDetectorProvider);
    expect(state.countingMode, RepCountingMode.voice);
    expect(state.isSessionActive, isTrue);
    expect(state.status, DetectorStatus.counting);
    expect(state.voice.status, VoiceSessionStatus.listening);
    expect(camera.initializeCalls, 0);
    expect(faceDetector.initializeCalls, 0);
  });

  test('service receives the resolved locale and on-device preference', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    expect(speech.initializeCalls, 1);
    expect(speech.startCalls, 1);
    expect(speech.lastLocaleId, 'en_US');
    expect(speech.lastPreferOnDevice, isFalse);
    expect(container.read(repDetectorProvider).voice.localeId, 'en_US');
  });

  test('transcripts set the count monotonically', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    final notifier = container.read(repDetectorProvider.notifier);

    speech.emitTranscript(
      const VoiceTranscript(text: 'twenty three', isFinal: false),
    );
    var state = container.read(repDetectorProvider);
    expect(state.repCount, 23);
    expect(state.voice.lastSpokenNumber, 23);
    expect(state.voice.lastTranscript, 'twenty three');

    speech.emitTranscript(
      const VoiceTranscript(text: 'twenty four', isFinal: true),
    );
    expect(container.read(repDetectorProvider).repCount, 24);

    // A lower absolute number is ignored; a partial result never counts twice.
    speech.emitTranscript(const VoiceTranscript(text: 'ten', isFinal: true));
    expect(container.read(repDetectorProvider).repCount, 24);
    speech.emitTranscript(
      const VoiceTranscript(text: 'twenty', isFinal: false),
    );
    expect(container.read(repDetectorProvider).repCount, 24);

    // Manual corrections stay in sync with the voice counter.
    notifier.adjustReps(-1);
    expect(container.read(repDetectorProvider).repCount, 23);
    speech.emitTranscript(
      const VoiceTranscript(text: 'twenty four', isFinal: true),
    );
    expect(container.read(repDetectorProvider).repCount, 24);
  });

  test('low-confidence transcripts are displayed but not counted', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitTranscript(
      const VoiceTranscript(
        text: 'twelve',
        isFinal: false,
        confidence: 0.2,
      ),
    );

    final state = container.read(repDetectorProvider);
    expect(state.repCount, 0);
    expect(state.voice.lastTranscript, 'twelve');
    expect(state.voice.lastSpokenNumber, 12);

    // Slightly stronger partials are accepted for responsive counting.
    speech.emitTranscript(
      const VoiceTranscript(
        text: 'twelve',
        isFinal: false,
        confidence: 0.25,
      ),
    );
    expect(container.read(repDetectorProvider).repCount, 12);
  });

  test('fast merged numbers advance to the last spoken rep', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitTranscript(const VoiceTranscript(text: '2', isFinal: false));
    expect(container.read(repDetectorProvider).repCount, 2);

    speech.emitTranscript(const VoiceTranscript(text: '23', isFinal: false));
    var state = container.read(repDetectorProvider);
    expect(state.repCount, 3);
    expect(state.voice.lastSpokenNumber, 3);

    speech.emitTranscript(const VoiceTranscript(text: '234', isFinal: false));
    expect(container.read(repDetectorProvider).repCount, 4);

    // The final result for the same utterance must not count again.
    speech.emitTranscript(const VoiceTranscript(text: '234', isFinal: true));
    state = container.read(repDetectorProvider);
    expect(state.repCount, 4);
    expect(state.voice.lastSpokenNumber, 4);
  });

  test('fast digits at session start unpack into sequential reps', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitTranscript(const VoiceTranscript(text: '12', isFinal: false));
    expect(container.read(repDetectorProvider).repCount, 2);
    expect(
      container.read(repDetectorProvider).voice.lastSpokenNumber,
      2,
    );

    speech.emitTranscript(const VoiceTranscript(text: '123', isFinal: false));
    expect(container.read(repDetectorProvider).repCount, 3);
  });

  test('normal utterance completion restarts quickly', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitStatus(VoiceRecognitionStatus.done);
    expect(
      container.read(repDetectorProvider).voice.status,
      VoiceSessionStatus.restarting,
    );

    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(speech.startCalls, 2);
    expect(
      container.read(repDetectorProvider).voice.status,
      VoiceSessionStatus.listening,
    );
  });

  test('pause cancels the service and resume starts it again', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    final notifier = container.read(repDetectorProvider.notifier);

    notifier.setPaused(true);
    var state = container.read(repDetectorProvider);
    expect(state.isPaused, isTrue);
    expect(state.voice.status, VoiceSessionStatus.paused);
    expect(speech.cancelCalls, 1);

    notifier.setPaused(false);
    state = container.read(repDetectorProvider);
    expect(state.isPaused, isFalse);
    expect(state.voice.status, VoiceSessionStatus.listening);
    expect(speech.startCalls, 2);
  });

  test('lifecycle pause and resume behave like the pause button', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    final notifier = container.read(repDetectorProvider.notifier);

    notifier.setLifecyclePaused(true);
    expect(container.read(repDetectorProvider).isPaused, isTrue);
    expect(speech.cancelCalls, 1);

    notifier.setLifecyclePaused(false);
    expect(container.read(repDetectorProvider).isPaused, isFalse);
    expect(speech.startCalls, 2);
  });

  test('rest start pauses the microphone and rest end resumes it', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    final rest = container.read(restTimerProvider.notifier);

    rest.start();
    expect(container.read(repDetectorProvider).voice.status,
        VoiceSessionStatus.paused);
    expect(speech.cancelCalls, 1);

    rest.cancel();
    expect(container.read(repDetectorProvider).voice.status,
        VoiceSessionStatus.listening);
    expect(speech.startCalls, 2);
  });

  test('stopSession cancels the service and ignores stale callbacks', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    final notifier = container.read(repDetectorProvider.notifier);

    await notifier.stopSession();
    expect(container.read(repDetectorProvider).isSessionActive, isFalse);
    expect(speech.cancelCalls, 1);

    speech.emitTranscript(
      const VoiceTranscript(text: 'thirty', isFinal: true),
    );
    expect(container.read(repDetectorProvider).repCount, 0);
  });

  test('permission denial keeps the session usable manually', () async {
    final container = await startVoice(
      availability: VoiceRecognitionAvailability.permissionDenied,
    );
    addTearDown(container.dispose);

    var state = container.read(repDetectorProvider);
    expect(state.isSessionActive, isTrue);
    expect(state.voice.status, VoiceSessionStatus.permissionDenied);
    expect(state.voice.errorMessage, isNotEmpty);
    expect(speech.startCalls, 0);
    expect(camera.initializeCalls, 0);

    container.read(repDetectorProvider.notifier).adjustReps(1);
    state = container.read(repDetectorProvider);
    expect(state.repCount, 1);
  });

  test('unsupported device keeps the session usable manually', () async {
    final container = await startVoice(
      availability: VoiceRecognitionAvailability.unsupported,
    );
    addTearDown(container.dispose);

    final state = container.read(repDetectorProvider);
    expect(state.isSessionActive, isTrue);
    expect(state.voice.status, VoiceSessionStatus.unavailable);
    expect(state.voice.errorMessage, isNotEmpty);
    expect(speech.startCalls, 0);
  });

  test('transient errors schedule a restart', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitError(VoiceRecognitionError.noMatch);
    expect(container.read(repDetectorProvider).voice.status,
        VoiceSessionStatus.restarting);

    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(speech.startCalls, 2);
    expect(container.read(repDetectorProvider).voice.status,
        VoiceSessionStatus.listening);
  });

  test('permanent errors stop the loop', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitError(VoiceRecognitionError.permissionDenied);
    expect(container.read(repDetectorProvider).voice.status,
        VoiceSessionStatus.permissionDenied);

    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(speech.startCalls, 1);
  });

  test('a single spoken digit is counted on the first utterance', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitTranscript(const VoiceTranscript(text: 'one', isFinal: true));
    expect(container.read(repDetectorProvider).repCount, 1);

    // Repeating the same digit within one utterance still counts once.
    speech.emitTranscript(
      const VoiceTranscript(text: 'one one one', isFinal: true),
    );
    expect(container.read(repDetectorProvider).repCount, 1);
  });

  test('counts 1 to 50 without double-counting partials', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    for (var rep = 1; rep <= 50; rep++) {
      speech.emitTranscript(
        VoiceTranscript(text: '$rep', isFinal: false),
      );
      expect(container.read(repDetectorProvider).repCount, rep);

      // The final result for the same utterance must not count again.
      speech.emitTranscript(VoiceTranscript(text: '$rep', isFinal: true));
      expect(container.read(repDetectorProvider).repCount, rep);
    }
  });

  test('skipped numbers self-heal with the next spoken number', () async {
    final container = await startVoice();
    addTearDown(container.dispose);

    speech.emitTranscript(const VoiceTranscript(text: '10', isFinal: true));
    speech.emitTranscript(const VoiceTranscript(text: '12', isFinal: true));
    expect(container.read(repDetectorProvider).repCount, 12);

    // Late/duplicate lower numbers do not roll the count back.
    speech.emitTranscript(const VoiceTranscript(text: '11', isFinal: true));
    expect(container.read(repDetectorProvider).repCount, 12);
  });

  test('finishAndSave still persists voice reps', () async {
    final container = await startVoice();
    addTearDown(container.dispose);
    await container.read(workoutRepositoryProvider).ensureDefaults();

    speech.emitTranscript(
      const VoiceTranscript(text: 'twelve', isFinal: true),
    );
    expect(container.read(repDetectorProvider).repCount, 12);

    final saved = await container
        .read(repDetectorProvider.notifier)
        .finishAndSave();
    expect(saved, isNotNull);
    expect(saved!.repCount, 12);
    expect(saved.id, isNotEmpty);

    final sessions = await database.select(database.workoutSessions).get();
    expect(sessions, hasLength(1));
    expect(sessions.single.repCount, 12);
    expect(sessions.single.id, saved.id);
  });
}
