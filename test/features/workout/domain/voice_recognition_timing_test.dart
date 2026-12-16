import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/voice_recognition_timing.dart';

void main() {
  group('timingForNextRep', () {
    test('single digit next rep gets fast timing', () {
      final timing = timingForNextRep(0);
      expect(timing.pauseFor, const Duration(milliseconds: 400));
      expect(timing.listenFor, const Duration(milliseconds: 1500));
    });

    test('two digit next rep gets longer timing', () {
      final timing = timingForNextRep(9); // next is 10
      expect(timing.pauseFor, const Duration(milliseconds: 520));
      expect(timing.listenFor, const Duration(milliseconds: 2200));
    });

    test('three digit next rep gets even longer timing', () {
      final timing = timingForNextRep(99); // next is 100
      expect(timing.pauseFor, const Duration(milliseconds: 640));
      expect(timing.listenFor, const Duration(milliseconds: 2900));
    });

    test('four digit next rep gets the longest timing', () {
      final timing = timingForNextRep(999); // next is 1000
      expect(timing.pauseFor, const Duration(milliseconds: 760));
      expect(timing.listenFor, const Duration(milliseconds: 3600));
    });

    test('more reps always widen the timing', () {
      final one = timingForNextRep(0);
      final two = timingForNextRep(9);
      final three = timingForNextRep(99);
      final four = timingForNextRep(999);
      expect(one.listenFor, lessThan(two.listenFor));
      expect(two.listenFor, lessThan(three.listenFor));
      expect(three.listenFor, lessThan(four.listenFor));
      expect(one.pauseFor, lessThan(two.pauseFor));
      expect(two.pauseFor, lessThan(three.pauseFor));
      expect(three.pauseFor, lessThan(four.pauseFor));
    });
  });
}
