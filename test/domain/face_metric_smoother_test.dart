import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/face_metric_smoother.dart';

void main() {
  group('FaceMetricSmoother', () {
    test('returns the reading while the window is still filling', () {
      final smoother = FaceMetricSmoother();
      expect(smoother.add(100), 100);
      expect(smoother.add(120), 110);
    });

    test('rejects a single-frame spike', () {
      final smoother = FaceMetricSmoother();
      smoother.add(100);
      smoother.add(100);
      // A one-frame jump to 300 must not move the smoothed metric.
      expect(smoother.add(300), 100);
      expect(smoother.add(100), 100);
    });

    test('follows a sustained push-up movement', () {
      final smoother = FaceMetricSmoother();
      smoother.add(100);
      smoother.add(100);
      // One high frame is ignored; a second confirms the down movement.
      expect(smoother.add(115), 100);
      expect(smoother.add(115), 115);
      // Return to the top is followed after the median updates.
      expect(smoother.add(100), 115);
      expect(smoother.add(100), 100);
    });

    test('reset discards previous readings', () {
      final smoother = FaceMetricSmoother();
      smoother.add(100);
      smoother.add(100);
      smoother.add(300);
      smoother.reset();
      expect(smoother.add(50), 50);
    });
  });
}
