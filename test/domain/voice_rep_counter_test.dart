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
}
