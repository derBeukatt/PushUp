import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/face_metric.dart';

void main() {
  group('reliableFaceAreaMetric', () {
    test('returns box area for a face safely inside the frame', () {
      final area = reliableFaceAreaMetric(
        const Rect.fromLTWH(400, 300, 200, 250),
        frameWidth: 1000,
        frameHeight: 1000,
      );
      expect(area, 50000);
    });

    test('ignores a face drifting into the lower edge', () {
      // A partial/clipped face near or past the bottom edge produces an
      // unstable bounding box area and must not drive rep detection.
      expect(
        reliableFaceAreaMetric(
          const Rect.fromLTWH(400, 740, 200, 250),
          frameWidth: 1000,
          frameHeight: 1000,
        ),
        isNull,
      );
      expect(
        reliableFaceAreaMetric(
          const Rect.fromLTWH(400, 820, 200, 260),
          frameWidth: 1000,
          frameHeight: 1000,
        ),
        isNull,
      );
    });

    test('ignores faces near any frame edge', () {
      for (final box in const [
        Rect.fromLTWH(20, 300, 200, 220), // left margin
        Rect.fromLTWH(800, 300, 200, 220), // right margin
        Rect.fromLTWH(400, 20, 200, 220), // top margin
        Rect.fromLTWH(400, 770, 200, 220), // bottom margin
      ]) {
        expect(
          reliableFaceAreaMetric(box, frameWidth: 1000, frameHeight: 1000),
          isNull,
        );
      }
    });

    test('normalizes the face center into frame coordinates', () {
      final center = normalizedFaceCenter(
        const Rect.fromLTWH(400, 200, 200, 200),
        frameWidth: 1000,
        frameHeight: 1000,
      );
      expect(center, isNotNull);
      expect(center!.dx, closeTo(0.5, 0.0001));
      expect(center.dy, closeTo(0.3, 0.0001));
    });

    test('rejects degenerate boxes and invalid frame sizes', () {
      expect(
        reliableFaceAreaMetric(
          const Rect.fromLTWH(400, 300, 0, 220),
          frameWidth: 1000,
          frameHeight: 1000,
        ),
        isNull,
      );
      expect(
        reliableFaceAreaMetric(
          const Rect.fromLTWH(400, 300, 200, 220),
          frameWidth: 0,
          frameHeight: 1000,
        ),
        isNull,
      );
    });
  });
}
