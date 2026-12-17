import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/workout/domain/voice_rep_counter.dart';

void main() {
  final now = DateTime(2026, 1, 1, 12);

  test('first number sets the count', () {
    final counter = VoiceRepCounter();
    final update = counter.accept(spoken: 12, now: now);
    expect(update.accepted, isTrue);
    expect(update.count, 12);
    expect(counter.count, 12);
    expect(counter.lastSpoken, 12);
  });

  test('cumulative partials are idempotent', () {
    final counter = VoiceRepCounter();
    expect(counter.accept(spoken: 20, now: now).accepted, isTrue);
    final duplicate = counter.accept(spoken: 20, now: now);
    expect(duplicate.accepted, isFalse);
    expect(duplicate.rejection, VoiceCountRejection.lowerOrEqual);
    expect(counter.count, 20);

    expect(counter.accept(spoken: 23, now: now).accepted, isTrue);
    expect(counter.count, 23);
  });

  test('equal and lower values are rejected', () {
    final counter = VoiceRepCounter()..setCount(12);
    final lower = counter.accept(spoken: 8, now: now);
    expect(lower.accepted, isFalse);
    expect(lower.rejection, VoiceCountRejection.lowerOrEqual);
    expect(counter.count, 12);

    final equal = counter.accept(spoken: 12, now: now);
    expect(equal.accepted, isFalse);
    expect(equal.rejection, VoiceCountRejection.lowerOrEqual);
    expect(counter.count, 12);
  });

  test('jumps up are accepted and self-heal skipped numbers', () {
    final counter = VoiceRepCounter()..setCount(8);
    final jump = counter.accept(spoken: 10, now: now);
    expect(jump.accepted, isTrue);
    expect(counter.count, 10);
  });

  test('values above the maximum are rejected', () {
    final counter = VoiceRepCounter(maxCount: 50);
    final tooLarge = counter.accept(spoken: 51, now: now);
    expect(tooLarge.accepted, isFalse);
    expect(tooLarge.rejection, VoiceCountRejection.tooLarge);
    expect(counter.count, 0);

    final negative = counter.accept(spoken: -1, now: now);
    expect(negative.accepted, isFalse);
    expect(negative.rejection, VoiceCountRejection.tooLarge);
  });

  test('setCount syncs manual corrections and clamps', () {
    final counter = VoiceRepCounter(maxCount: 100);
    counter.setCount(30);
    expect(counter.count, 30);

    counter.setCount(-5);
    expect(counter.count, 0);

    counter.setCount(150);
    expect(counter.count, 100);
  });

  test('reset returns to zero and clears the last spoken value', () {
    final counter = VoiceRepCounter();
    counter.accept(spoken: 9, now: now);
    expect(counter.lastSpoken, 9);

    counter.reset();
    expect(counter.count, 0);
    expect(counter.lastSpoken, isNull);
  });

  group('merged fast numbers', () {
    test('unpacks single-digit sequences from the current count', () {
      final counter = VoiceRepCounter();
      counter.accept(spoken: 2, now: now);

      final merged = counter.accept(spoken: 23, now: now);
      expect(merged.accepted, isTrue);
      expect(merged.spoken, 23);
      expect(merged.interpreted, 3);
      expect(merged.wasInterpreted, isTrue);
      expect(merged.count, 3);
      expect(counter.lastSpoken, 3);

      final next = counter.accept(spoken: 34, now: now);
      expect(next.accepted, isTrue);
      expect(next.count, 4);
    });

    test('unpacks a sequence that starts at the next rep', () {
      final counter = VoiceRepCounter();
      counter.accept(spoken: 1, now: now);

      final update = counter.accept(spoken: 23, now: now);
      expect(update.accepted, isTrue);
      expect(update.count, 3);
    });

    test('unpacks cumulative digit partials', () {
      final counter = VoiceRepCounter();
      expect(counter.accept(spoken: 1, now: now).count, 1);
      expect(counter.accept(spoken: 12, now: now).count, 2);
      expect(counter.accept(spoken: 123, now: now).count, 3);
      expect(counter.accept(spoken: 1234, now: now).count, 4);

      final duplicate = counter.accept(spoken: 1234, now: now);
      expect(duplicate.accepted, isFalse);
      expect(duplicate.rejection, VoiceCountRejection.lowerOrEqual);
      expect(duplicate.interpreted, 4);
      expect(counter.count, 4);
    });

    test('unpacks multi-digit sequences', () {
      final counter = VoiceRepCounter()..setCount(18);
      final update = counter.accept(spoken: 1920, now: now);
      expect(update.accepted, isTrue);
      expect(update.interpreted, 20);
      expect(update.count, 20);

      counter.setCount(98);
      final hundreds = counter.accept(spoken: 99100, now: now);
      expect(hundreds.accepted, isTrue);
      expect(hundreds.interpreted, 100);
      expect(hundreds.count, 100);
    });

    test('unpacks digit tokens at session start but not spoken words', () {
      final digitsCounter = VoiceRepCounter();
      final digits = digitsCounter.accept(
        spoken: 12,
        now: now,
        fromDigits: true,
      );
      expect(digits.accepted, isTrue);
      expect(digits.interpreted, 2);
      expect(digits.count, 2);

      final wordCounter = VoiceRepCounter();
      final word = wordCounter.accept(spoken: 12, now: now);
      expect(word.accepted, isTrue);
      expect(word.interpreted, isNull);
      expect(word.count, 12);
    });

    test('keeps legitimate higher absolute numbers', () {
      final atStart = VoiceRepCounter().accept(spoken: 23, now: now);
      expect(atStart.accepted, isTrue);
      expect(atStart.count, 23);

      final near = VoiceRepCounter()..setCount(22);
      final next = near.accept(spoken: 23, now: now);
      expect(next.accepted, isTrue);
      expect(next.interpreted, isNull);
      expect(next.count, 23);

      final selfHeal = VoiceRepCounter()..setCount(18);
      final jumped = selfHeal.accept(spoken: 23, now: now);
      expect(jumped.accepted, isTrue);
      expect(jumped.count, 23);
    });

    test('rejects implausible jumps and recovers on the next number', () {
      final counter = VoiceRepCounter()..setCount(2);
      final bad = counter.accept(spoken: 26, now: now);
      expect(bad.accepted, isFalse);
      expect(bad.rejection, VoiceCountRejection.implausibleJump);
      expect(counter.count, 2);

      final next = counter.accept(spoken: 7, now: now);
      expect(next.accepted, isTrue);
      expect(counter.count, 7);

      final lateDuplicate = VoiceRepCounter()..setCount(5);
      final stale = lateDuplicate.accept(spoken: 23, now: now);
      expect(stale.accepted, isFalse);
      expect(stale.rejection, VoiceCountRejection.implausibleJump);
    });

    test('allows self-healing jumps up to the guard limit', () {
      final counter = VoiceRepCounter()..setCount(10);
      expect(counter.accept(spoken: 20, now: now).accepted, isTrue);
      expect(counter.count, 20);

      counter.setCount(10);
      final tooFar = counter.accept(spoken: 21, now: now);
      expect(tooFar.accepted, isFalse);
      expect(tooFar.rejection, VoiceCountRejection.implausibleJump);
    });
  });
}
