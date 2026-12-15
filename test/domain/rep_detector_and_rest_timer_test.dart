import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/rep_detector.dart';
import 'package:pushup_tracker/features/workout/domain/rest_timer.dart';

void main() {
  group('RepDetector', () {
    test('counts a valid up->down->up cycle once', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(100.0);
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      // Up phase, face at baseline distance.
      var result = detector.detect(faceMetric: 100.0, now: now);
      expect(result.repCount, 0);
      expect(result.phase, RepPhase.up);

      // Move closer -> down phase.
      result = detector.detect(
        faceMetric: 115.0,
        now: now.add(const Duration(milliseconds: 200)),
      );
      expect(result.phase, RepPhase.down);

      // Return to baseline -> rep counted.
      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 400)),
      );
      expect(result.repCount, 1);
      expect(result.phase, RepPhase.up);
      expect(result.repJustCounted, isTrue);
    });

    test('ignores tiny head nods below the down threshold', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(100.0);

      final result = detector.detect(
        faceMetric: 108.0,
        now: DateTime(2026, 12, 14, 8, 0, 0),
      );
      expect(result.phase, RepPhase.up);
      expect(result.repCount, 0);
    });

    test('prevents double counting within the debounce window', () {
      final detector = RepDetector(sensitivity: RepSensitivity.easy);
      detector.setBaseline(100.0);
      var now = DateTime(2026, 12, 14, 8, 0, 0);

      // First valid rep: down at +200ms, up at +400ms.
      detector.detect(
        faceMetric: 106.0,
        now: now.add(const Duration(milliseconds: 200)),
      );
      detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 400)),
      );
      expect(detector.repCount, 1);

      // Immediately attempt another rep within the easy debounce (300ms).
      detector.detect(
        faceMetric: 106.0,
        now: now.add(const Duration(milliseconds: 550)),
      );
      detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 650)),
      );
      expect(detector.repCount, 1);

      // After the debounce window, a new rep counts.
      detector.detect(
        faceMetric: 106.0,
        now: now.add(const Duration(milliseconds: 1100)),
      );
      detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 1300)),
      );
      expect(detector.repCount, 2);
    });

    test('pauses counting when no face is visible', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(100.0);
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      detector.detect(faceMetric: 115.0, now: now); // enter down
      final noFace = detector.detect(
        faceMetric: null,
        now: now.add(const Duration(milliseconds: 100)),
      );
      expect(noFace.status, DetectorStatus.noFace);
      expect(noFace.repCount, 0);

      // Face returns and completes the cycle -> still 0 because down was interrupted.
      final back = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 200)),
      );
      expect(back.repCount, 0);
    });

    test('stricter sensitivity requires a larger movement', () {
      final strict = RepDetector(sensitivity: RepSensitivity.strict);
      strict.setBaseline(100.0);
      final easy = RepDetector(sensitivity: RepSensitivity.easy);
      easy.setBaseline(100.0);
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      // 12% movement exceeds easy threshold (10%) but not strict (16%),
      // so easy enters down while strict stays up.
      strict.detect(faceMetric: 112.0, now: now);
      easy.detect(faceMetric: 112.0, now: now);
      expect(strict.phase, RepPhase.up);
      expect(easy.phase, RepPhase.down);

      // Returning to baseline exits down; easy counts the rep, strict does not
      // because the peak amplitude never reached its threshold.
      final strictResult = strict.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 300)),
      );
      final easyResult = easy.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 300)),
      );
      expect(easyResult.repCount, 1);
      expect(strictResult.repCount, 0);
    });

    test('manual baseline and reset work', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(200.0);
      expect(detector.baseline, 200.0);
      expect(detector.isCalibrated, isTrue);

      detector.resetCount();
      expect(detector.repCount, 0);
      expect(detector.baseline, 200.0);
    });

    test('unstable device frames cannot start or finish a rep', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(100.0);
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      // Tilted frame with a large face metric is ignored.
      var result = detector.detect(
        faceMetric: 130.0,
        now: now,
        isStable: false,
      );
      expect(result.phase, RepPhase.up);
      expect(result.repCount, 0);

      // A genuine down phase is aborted when the device becomes unstable.
      result = detector.detect(
        faceMetric: 115.0,
        now: now.add(const Duration(milliseconds: 200)),
      );
      expect(result.phase, RepPhase.down);

      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 300)),
        isStable: false,
      );
      expect(result.phase, RepPhase.up);
      expect(result.repCount, 0);

      // Returning to a stable frame with a normal metric does not count.
      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 400)),
      );
      expect(result.repCount, 0);
    });

    test('calibration waits longer and restarts on unstable frames', () {
      final detector = RepDetector(
        sensitivity: RepSensitivity.normal,
        calibrationDuration: const Duration(seconds: 2),
      );
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      var result = detector.detect(faceMetric: 100.0, now: now);
      expect(result.status, DetectorStatus.calibrating);
      expect(result.baseline, isNull);
      detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 1500)),
      );

      // Moving off-center/tilted mid-calibration discards collected samples.
      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 1600)),
        isStable: false,
      );
      expect(result.status, DetectorStatus.calibrating);
      expect(result.baseline, isNull);

      // A fresh full stable hold is required from the restart point.
      final restartedAt = now.add(const Duration(milliseconds: 1600));
      result = detector.detect(
        faceMetric: 100.0,
        now: restartedAt.add(const Duration(milliseconds: 100)),
      );
      expect(result.status, DetectorStatus.calibrating);
      result = detector.detect(
        faceMetric: 100.0,
        now: restartedAt.add(const Duration(milliseconds: 1900)),
      );
      expect(result.status, DetectorStatus.calibrating);
      expect(result.baseline, isNull);

      result = detector.detect(
        faceMetric: 100.0,
        now: restartedAt.add(const Duration(milliseconds: 2100)),
      );
      expect(result.status, DetectorStatus.counting);
      expect(result.baseline, 100.0);
    });

    test('calibration restarts if the face disappears briefly', () {
      final detector = RepDetector(
        sensitivity: RepSensitivity.normal,
        calibrationDuration: const Duration(seconds: 2),
      );
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      detector.detect(faceMetric: 100.0, now: now);
      detector.detect(
        faceMetric: null,
        now: now.add(const Duration(milliseconds: 500)),
      );
      var result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 600)),
      );
      expect(result.status, DetectorStatus.calibrating);

      // Even after 2s from the original start, only 1.9s have elapsed since
      // the face returned, so calibration must still be pending.
      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 2500)),
      );
      expect(result.status, DetectorStatus.calibrating);
      expect(result.baseline, isNull);

      result = detector.detect(
        faceMetric: 100.0,
        now: now.add(const Duration(milliseconds: 2600)),
      );
      expect(result.status, DetectorStatus.counting);
      expect(result.baseline, 100.0);
    });

    test('user pause freezes the detector', () {
      final detector = RepDetector(sensitivity: RepSensitivity.normal);
      detector.setBaseline(100.0);
      final now = DateTime(2026, 12, 14, 8, 0, 0);

      detector.setPaused(true);
      final result = detector.detect(faceMetric: 115.0, now: now);
      expect(result.status, DetectorStatus.paused);
      expect(result.repCount, 0);

      detector.setPaused(false);
      final active = detector.detect(
        faceMetric: 115.0,
        now: now.add(const Duration(milliseconds: 200)),
      );
      expect(active.status, DetectorStatus.counting);
      expect(active.phase, RepPhase.down);
    });
  });

  group('RestTimer', () {
    test('defaults to one minute and is not running', () {
      final timer = RestTimer();
      expect(timer.duration, const Duration(minutes: 1));
      expect(timer.isRunning, isFalse);
      expect(timer.isExpired, isFalse);
    });

    test('counts down from start', () {
      final timer = RestTimer(duration: const Duration(seconds: 30));
      final start = DateTime(2026, 12, 14, 8, 0, 0);
      timer.start(start);

      expect(
        timer.remainingAt(start.add(const Duration(seconds: 5))),
        const Duration(seconds: 25),
      );
      expect(
        timer.remainingAt(start.add(const Duration(seconds: 30))),
        Duration.zero,
      );
      expect(
        timer.remainingAt(start.add(const Duration(seconds: 60))),
        Duration.zero,
      );
      expect(timer.isExpiredAt(start.add(const Duration(seconds: 30))), isTrue);
    });

    test('cancel stops the timer', () {
      final timer = RestTimer(duration: const Duration(minutes: 1));
      final start = DateTime(2026, 12, 14, 8, 0, 0);
      timer.start(start);
      timer.cancel();

      expect(timer.isRunning, isFalse);
      expect(
        timer.remainingAt(start.add(const Duration(seconds: 10))),
        const Duration(minutes: 1),
      );
    });

    test('adjustSeconds changes duration within bounds', () {
      final timer = RestTimer();
      expect(timer.adjustSeconds(15), const Duration(seconds: 75));
      expect(timer.adjustSeconds(-15), const Duration(minutes: 1));
      // 60s - 45s = 15s, the minimum allowed.
      expect(timer.adjustSeconds(-45), const Duration(seconds: 15));
    });

    test('rejects duration below 15 seconds', () {
      final timer = RestTimer(duration: const Duration(seconds: 30));
      expect(() => timer.adjustSeconds(-30), throwsArgumentError);
      expect(() => timer.adjustSeconds(-60), throwsArgumentError);
      expect(
        () => timer.setDuration(const Duration(seconds: 10)),
        throwsArgumentError,
      );
    });
  });
}
