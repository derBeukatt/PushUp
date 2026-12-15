import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/device_tilt_stabilizer.dart';

void main() {
  group('DeviceTiltStabilizer', () {
    final now = DateTime(2026, 12, 14, 8, 0, 0);

    DeviceTiltStabilizer createFilter() => DeviceTiltStabilizer(
      maxTiltDegrees: 5.0,
      maxAngularSpeed: 0.35,
      smoothing: 1.0,
      baselineSmoothing: 1.0,
      gyroStaleAfter: const Duration(milliseconds: 300),
    );

    test('allows detection when no sensors are available', () {
      final filter = createFilter();
      expect(filter.isStable(now), isTrue);
    });

    test('stays stable when device holds its calibrated orientation', () {
      final filter = createFilter();
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      filter.captureBaseline();

      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      expect(filter.tiltDegrees, closeTo(0, 0.01));
      expect(filter.isStable(now), isTrue);
    });

    test('becomes unstable when device tilts past the threshold', () {
      final filter = createFilter();
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      filter.captureBaseline();

      // Rotate 8° away from the baseline orientation.
      final angle = 8 * math.pi / 180;
      filter.addAccelerometer(
        x: 0,
        y: 9.81 * math.sin(angle),
        z: 9.81 * math.cos(angle),
      );
      expect(filter.tiltDegrees, closeTo(8, 0.01));
      expect(filter.isStable(now), isFalse);

      // Returning to the calibrated orientation restores stability.
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      expect(filter.isStable(now), isTrue);
    });

    test('ignores tiny orientation noise below the threshold', () {
      final filter = createFilter();
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      filter.captureBaseline();

      final angle = 3 * math.pi / 180;
      filter.addAccelerometer(
        x: 0,
        y: 9.81 * math.sin(angle),
        z: 9.81 * math.cos(angle),
      );
      expect(filter.tiltDegrees, closeTo(3, 0.01));
      expect(filter.isStable(now), isTrue);
    });

    test('flags active rotation from the gyroscope temporarily', () {
      final filter = createFilter();
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      filter.captureBaseline();

      filter.addGyroscope(x: 0, y: 0.8, z: 0, now: now);
      expect(filter.isStable(now), isFalse);

      // Once the gyro sample is stale the device is treated as steady again.
      expect(
        filter.isStable(now.add(const Duration(milliseconds: 301))),
        isTrue,
      );
    });

    test('resetBaseline requires a fresh baseline capture', () {
      final filter = createFilter();
      filter.addAccelerometer(x: 0, y: 0, z: 9.81);
      filter.captureBaseline();
      expect(filter.hasBaseline, isTrue);

      filter.resetBaseline();
      expect(filter.hasBaseline, isFalse);

      final angle = 8 * math.pi / 180;
      filter.addAccelerometer(
        x: 0,
        y: 9.81 * math.sin(angle),
        z: 9.81 * math.cos(angle),
      );
      expect(filter.isStable(now), isTrue);
      filter.captureBaseline();
      expect(filter.hasBaseline, isTrue);
    });
  });
}
