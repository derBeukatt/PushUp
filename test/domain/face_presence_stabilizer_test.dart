import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/face_presence_stabilizer.dart';

void main() {
  group('FacePresenceStabilizer', () {
    final t0 = DateTime(2026, 12, 14, 8, 0, 0);

    test('requires the enter delay before reporting a face', () {
      final filter = FacePresenceStabilizer(
        enterDelay: const Duration(milliseconds: 200),
        exitDelay: const Duration(milliseconds: 700),
      );

      expect(filter.update(hasFace: true, now: t0), isFalse);
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 199)),
        ),
        isFalse,
      );
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        isTrue,
      );
    });

    test('brief detector dropouts do not clear a present face', () {
      final filter = FacePresenceStabilizer(
        enterDelay: const Duration(milliseconds: 200),
        exitDelay: const Duration(milliseconds: 700),
      );
      filter.update(hasFace: true, now: t0);
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        isTrue,
      );

      final dropoutStart = t0.add(const Duration(seconds: 1));
      // A single missing frame is held as present.
      expect(filter.update(hasFace: false, now: dropoutStart), isTrue);
      expect(
        filter.update(
          hasFace: false,
          now: dropoutStart.add(const Duration(milliseconds: 300)),
        ),
        isTrue,
      );
      // Face returns before the exit delay and resets the dropout window.
      expect(
        filter.update(
          hasFace: true,
          now: dropoutStart.add(const Duration(milliseconds: 400)),
        ),
        isTrue,
      );
      expect(
        filter.update(
          hasFace: false,
          now: dropoutStart.add(const Duration(milliseconds: 800)),
        ),
        isTrue,
      );
    });

    test('sustained absence clears the face after the exit delay', () {
      final filter = FacePresenceStabilizer(
        enterDelay: const Duration(milliseconds: 200),
        exitDelay: const Duration(milliseconds: 700),
      );
      filter.update(hasFace: true, now: t0);
      filter.update(
        hasFace: true,
        now: t0.add(const Duration(milliseconds: 200)),
      );

      final missingStart = t0.add(const Duration(seconds: 2));
      expect(filter.update(hasFace: false, now: missingStart), isTrue);
      expect(
        filter.update(
          hasFace: false,
          now: missingStart.add(const Duration(milliseconds: 699)),
        ),
        isTrue,
      );
      expect(
        filter.update(
          hasFace: false,
          now: missingStart.add(const Duration(milliseconds: 700)),
        ),
        isFalse,
      );
      expect(filter.isPresent, isFalse);
    });

    test('default exit delay clears a face promptly without flicker', () {
      final filter = FacePresenceStabilizer();
      filter.update(hasFace: true, now: t0);
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        isTrue,
      );

      final missingStart = t0.add(const Duration(seconds: 1));
      expect(filter.update(hasFace: false, now: missingStart), isTrue);
      // Brief dropouts shorter than the exit delay keep the face present.
      expect(
        filter.update(
          hasFace: false,
          now: missingStart.add(const Duration(milliseconds: 300)),
        ),
        isTrue,
      );
      // Sustained absence clears the face at 450ms, not 700ms.
      expect(
        filter.update(
          hasFace: false,
          now: missingStart.add(const Duration(milliseconds: 450)),
        ),
        isFalse,
      );
    });

    test('clearing and resetting require a fresh enter delay', () {
      final filter = FacePresenceStabilizer(
        enterDelay: const Duration(milliseconds: 200),
        exitDelay: const Duration(milliseconds: 700),
      );
      filter.update(hasFace: true, now: t0);
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 200)),
        ),
        isTrue,
      );

      filter.reset();
      expect(filter.isPresent, isFalse);
      expect(
        filter.update(hasFace: true, now: t0.add(const Duration(seconds: 5))),
        isFalse,
      );
    });

    test('intermittent flicker never becomes present', () {
      final filter = FacePresenceStabilizer(
        enterDelay: const Duration(milliseconds: 200),
        exitDelay: const Duration(milliseconds: 700),
      );

      expect(filter.update(hasFace: true, now: t0), isFalse);
      expect(
        filter.update(
          hasFace: false,
          now: t0.add(const Duration(milliseconds: 100)),
        ),
        isFalse,
      );
      // The previous present window is discarded on a missing frame.
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 150)),
        ),
        isFalse,
      );
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 300)),
        ),
        isFalse,
      );
      expect(
        filter.update(
          hasFace: true,
          now: t0.add(const Duration(milliseconds: 350)),
        ),
        isTrue,
      );
    });
  });
}
