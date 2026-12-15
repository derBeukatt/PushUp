import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pushup_tracker/features/workout/domain/face_calibration_stabilizer.dart';
import 'package:pushup_tracker/features/workout/domain/rep_counting_mode.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_providers.dart';
import 'package:pushup_tracker/features/workout/presentation/workout_screen.dart';

class _FixedRepDetectorNotifier extends RepDetectorNotifier {
  _FixedRepDetectorNotifier(this.initialState);

  final RepDetectorState initialState;

  @override
  RepDetectorState build() => initialState;
}

RepDetectorState _calibratingState({
  required FaceCalibrationGuidance guidance,
  required double progress,
}) {
  return RepDetectorState(
    detector: RepDetector(),
    result: RepDetectorResult(
      repCount: 0,
      phase: RepPhase.up,
      status: DetectorStatus.calibrating,
    ),
    status: DetectorStatus.calibrating,
    isSessionActive: true,
    sessionStartedAt: DateTime.now(),
    countingMode: RepCountingMode.auto,
    faceVisible: false,
    calibrationGuidance: guidance,
    calibrationProgress: progress,
  );
}

Widget _screenFor(RepDetectorState state) {
  return ProviderScope(
    overrides: [
      repDetectorProvider.overrideWith(() => _FixedRepDetectorNotifier(state)),
    ],
    child: const MaterialApp(home: WorkoutScreen()),
  );
}

void main() {
  testWidgets('asks the user to center their face during calibration', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenFor(
        _calibratingState(
          guidance: FaceCalibrationGuidance.moveToCenter,
          progress: 0,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Center your face in the frame'), findsOneWidget);
  });

  testWidgets('shows hold-still progress while calibration is holding', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenFor(
        _calibratingState(
          guidance: FaceCalibrationGuidance.holdStill,
          progress: 0.5,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Hold still, face centered — 50%'), findsOneWidget);
  });

  testWidgets('shows the starting hold prompt before progress builds', (
    tester,
  ) async {
    await tester.pumpWidget(
      _screenFor(
        _calibratingState(
          guidance: FaceCalibrationGuidance.holdStill,
          progress: 0,
        ),
      ),
    );
    await tester.pump();

    expect(
      find.text('Face centered — hold still to calibrate'),
      findsOneWidget,
    );
  });
}
