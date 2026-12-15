import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/face_calibration_stabilizer.dart';

void main() {
  group('FaceCalibrationStabilizer', () {
    final t0 = DateTime(2026, 12, 14, 8, 0, 0);

    test('asks for a face before anything is detected', () {
      final stabilizer = FaceCalibrationStabilizer();
      expect(
        stabilizer.update(center: null, metric: null, now: t0),
        FaceCalibrationGuidance.waitingForFace,
      );
      expect(stabilizer.progress, 0);
    });

    test('rejects a face outside the central calibration area', () {
      final stabilizer = FaceCalibrationStabilizer();
      expect(
        stabilizer.update(center: const Offset(0.9, 0.5), metric: 100, now: t0),
        FaceCalibrationGuidance.moveToCenter,
      );
      expect(
        stabilizer.update(
          center: const Offset(0.5, 0.1),
          metric: 100,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        FaceCalibrationGuidance.moveToCenter,
      );
      expect(stabilizer.progress, 0);
      expect(stabilizer.isCentered, isFalse);
    });

    test('requires a centered steady hold for the full duration', () {
      final stabilizer = FaceCalibrationStabilizer(
        holdDuration: const Duration(seconds: 2),
      );
      // First frame starts the hold but is not yet itself stable.
      expect(
        stabilizer.update(center: const Offset(0.5, 0.5), metric: 100, now: t0),
        FaceCalibrationGuidance.holdStill,
      );
      expect(stabilizer.isStableFrame, isFalse);

      expect(
        stabilizer.update(
          center: const Offset(0.505, 0.5),
          metric: 101,
          now: t0.add(const Duration(seconds: 1)),
        ),
        FaceCalibrationGuidance.holdStill,
      );
      expect(stabilizer.isStableFrame, isTrue);
      expect(stabilizer.progress, closeTo(0.5, 0.01));

      expect(
        stabilizer.update(
          center: const Offset(0.5, 0.505),
          metric: 100,
          now: t0.add(const Duration(seconds: 2)),
        ),
        FaceCalibrationGuidance.ready,
      );
      expect(stabilizer.progress, 1);
      expect(stabilizer.isCentered, isTrue);
    });

    test('movement or drift restarts the hold', () {
      final stabilizer = FaceCalibrationStabilizer(
        holdDuration: const Duration(seconds: 2),
      );
      stabilizer.update(center: const Offset(0.5, 0.5), metric: 100, now: t0);
      stabilizer.update(
        center: const Offset(0.5, 0.5),
        metric: 100,
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(stabilizer.progress, closeTo(0.5, 0.01));

      // Jump in position resets progress and marks the frame unstable.
      expect(
        stabilizer.update(
          center: const Offset(0.58, 0.5),
          metric: 100,
          now: t0.add(const Duration(milliseconds: 1200)),
        ),
        FaceCalibrationGuidance.holdStill,
      );
      expect(stabilizer.progress, 0);
      expect(stabilizer.isStableFrame, isFalse);

      // A new full hold is required from the reset point.
      final resetAt = t0.add(const Duration(milliseconds: 1200));
      stabilizer.update(
        center: const Offset(0.58, 0.5),
        metric: 100,
        now: resetAt.add(const Duration(milliseconds: 300)),
      );
      expect(
        stabilizer.update(
          center: const Offset(0.58, 0.5),
          metric: 100,
          now: resetAt.add(const Duration(milliseconds: 1900)),
        ),
        FaceCalibrationGuidance.holdStill,
      );
      expect(
        stabilizer.update(
          center: const Offset(0.58, 0.5),
          metric: 100,
          now: resetAt.add(const Duration(seconds: 2)),
        ),
        FaceCalibrationGuidance.ready,
      );
    });

    test('leaving the center or missing face clears progress', () {
      final stabilizer = FaceCalibrationStabilizer();
      stabilizer.update(center: const Offset(0.5, 0.5), metric: 100, now: t0);
      stabilizer.update(
        center: const Offset(0.5, 0.5),
        metric: 100,
        now: t0.add(const Duration(seconds: 1)),
      );
      expect(stabilizer.progress, greaterThan(0));

      expect(
        stabilizer.update(
          center: const Offset(0.2, 0.5),
          metric: 100,
          now: t0.add(const Duration(milliseconds: 1500)),
        ),
        FaceCalibrationGuidance.moveToCenter,
      );
      expect(stabilizer.progress, 0);
      expect(stabilizer.isStableFrame, isFalse);

      stabilizer.update(
        center: const Offset(0.5, 0.5),
        metric: 100,
        now: t0.add(const Duration(seconds: 2)),
      );
      expect(
        stabilizer.update(
          center: null,
          metric: null,
          now: t0.add(const Duration(milliseconds: 2500)),
        ),
        FaceCalibrationGuidance.waitingForFace,
      );
      expect(stabilizer.progress, 0);
    });

    test('reset returns to waiting for a face', () {
      final stabilizer = FaceCalibrationStabilizer();
      stabilizer.update(center: const Offset(0.5, 0.5), metric: 100, now: t0);
      stabilizer.reset();
      expect(stabilizer.guidance, FaceCalibrationGuidance.waitingForFace);
      expect(stabilizer.progress, 0);
    });
  });
}
