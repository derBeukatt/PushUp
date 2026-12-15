import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/face_position_stabilizer.dart';

void main() {
  group('FacePositionStabilizer', () {
    test('accepts any position before a baseline exists', () {
      final stabilizer = FacePositionStabilizer();
      expect(stabilizer.isAligned(const Offset(0.9, 0.9)), isTrue);
    });

    test('locks the averaged calibration center and rejects drift', () {
      final stabilizer = FacePositionStabilizer(
        maxOffsetXFraction: 0.18,
        maxOffsetYFraction: 0.22,
        baselineSmoothing: 0.5,
      );
      stabilizer.addCalibrationSample(const Offset(0.5, 0.5));
      stabilizer.addCalibrationSample(const Offset(0.52, 0.48));
      stabilizer.lock();

      expect(stabilizer.isAligned(const Offset(0.51, 0.49)), isTrue);
      expect(stabilizer.isAligned(const Offset(0.60, 0.62)), isTrue);
      // Moving the face toward the lower edge drifts past the anchor.
      expect(stabilizer.isAligned(const Offset(0.51, 0.76)), isFalse);
      expect(stabilizer.isAligned(const Offset(0.80, 0.49)), isFalse);
    });

    test('samples after lock are ignored and reset clears the anchor', () {
      final stabilizer = FacePositionStabilizer();
      stabilizer.addCalibrationSample(const Offset(0.5, 0.5));
      stabilizer.lock();
      stabilizer.addCalibrationSample(const Offset(0.9, 0.9));
      expect(stabilizer.isAligned(const Offset(0.5, 0.5)), isTrue);

      stabilizer.reset();
      expect(stabilizer.hasAnchor, isFalse);
      expect(stabilizer.isAligned(const Offset(0.9, 0.9)), isTrue);
    });
  });
}
