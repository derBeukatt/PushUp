import 'package:flutter_test/flutter_test.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_aggregator.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_sample.dart';
import 'package:pushup_tracker/features/health/domain/heart_rate_summary.dart';

void main() {
  const aggregator = HeartRateAggregator();
  final start = DateTime.utc(2026, 12, 17, 9, 0, 0);
  DateTime at(int seconds) => start.add(Duration(seconds: seconds));

  HeartRateSample sample(
    int second,
    int bpm, {
    String? source,
    String? device,
    String? uuid,
  }) {
    return HeartRateSample(
      at: at(second),
      bpm: bpm,
      sourceName: source,
      deviceModel: device,
      uuid: uuid,
    );
  }

  test('empty input produces a no-data summary', () {
    final summary = aggregator.aggregate(
      samples: const [],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.sampleCount, 0);
    expect(summary.samples, isEmpty);
    expect(summary.coverage, Duration.zero);
    expect(summary.confidence, HeartRateConfidence.low);
    expect(summary.averageBpm, 0);
  });

  test('one sample sets avg/min/max equal with low confidence', () {
    final summary = aggregator.aggregate(
      samples: [sample(30, 132)],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.averageBpm, 132);
    expect(summary.minBpm, 132);
    expect(summary.maxBpm, 132);
    expect(summary.sampleCount, 1);
    expect(summary.confidence, HeartRateConfidence.low);
    expect(summary.samples, hasLength(1));
  });

  test('multiple samples compute min/max and time-weighted average', () {
    // 10s at 120, 60s (capped) at 150, 40s at 180.
    final summary = aggregator.aggregate(
      samples: [sample(80, 180), sample(0, 120), sample(10, 150)],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.minBpm, 120);
    expect(summary.maxBpm, 180);
    expect(summary.averageBpm, 158);
    expect(summary.sampleCount, 3);
    expect(summary.coverage, const Duration(seconds: 110));
    expect(summary.confidence, HeartRateConfidence.medium);
  });

  test('samples outside the exact window are clipped', () {
    final summary = aggregator.aggregate(
      samples: [
        sample(-1, 100),
        sample(0, 120),
        sample(60, 140),
        sample(121, 200),
      ],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.sampleCount, 2);
    expect(summary.minBpm, 120);
    expect(summary.maxBpm, 140);
    expect(summary.samples.every((s) => !s.at.isBefore(start)), isTrue);
    expect(summary.samples.every((s) => !s.at.isAfter(at(120))), isTrue);
  });

  test('implausible BPM values are dropped', () {
    final summary = aggregator.aggregate(
      samples: [
        sample(0, 29),
        sample(10, 30),
        sample(20, 120),
        sample(30, 240),
        sample(40, 241),
      ],
      windowStart: start,
      windowEnd: at(60),
    );

    expect(summary.sampleCount, 3);
    expect(summary.minBpm, 30);
    expect(summary.maxBpm, 240);
  });

  test('duplicate UUID samples are removed', () {
    final summary = aggregator.aggregate(
      samples: [
        sample(10, 120, source: 'Phone', uuid: 'abc'),
        sample(10, 125, source: 'Watch', uuid: 'abc'),
        sample(10, 140, source: 'Phone', uuid: 'def'),
      ],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.sampleCount, 2);
    expect(summary.minBpm, 120);
    expect(summary.maxBpm, 140);
  });

  test('samples without UUID dedupe by source, timestamp, and bpm', () {
    final summary = aggregator.aggregate(
      samples: [
        sample(10, 120, source: 'Watch'),
        sample(10, 120, source: 'Watch'),
        sample(10, 130, source: 'Watch'),
      ],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.sampleCount, 2);
  });

  test('large gaps are capped at 60 seconds', () {
    // Both samples contribute 60s; without the cap the first would dominate.
    final summary = aggregator.aggregate(
      samples: [sample(0, 100), sample(200, 160)],
      windowStart: start,
      windowEnd: at(300),
    );

    expect(summary.averageBpm, 130);
    expect(summary.coverage, const Duration(seconds: 120));
  });

  test('confidence thresholds reflect sample count and coverage', () {
    // High: 10 samples covering 60% of a 100s workout.
    final dense = <HeartRateSample>[
      for (var i = 0; i < 10; i++) sample(i * 6, 120),
    ];
    final high = aggregator.aggregate(
      samples: dense,
      windowStart: start,
      windowEnd: at(100),
    );
    expect(high.confidence, HeartRateConfidence.high);

    // Medium: 3 samples covering enough time.
    final medium = aggregator.aggregate(
      samples: [sample(0, 120), sample(20, 130), sample(40, 140)],
      windowStart: start,
      windowEnd: at(100),
    );
    expect(medium.confidence, HeartRateConfidence.medium);

    // Low: 3 samples covering too little of a long workout.
    final lowCoverage = aggregator.aggregate(
      samples: [sample(0, 120), sample(2, 130), sample(4, 140)],
      windowStart: start,
      windowEnd: at(1000),
    );
    expect(lowCoverage.confidence, HeartRateConfidence.low);
  });

  test('downsampling preserves summary values and caps series length', () {
    final samples = <HeartRateSample>[
      for (var i = 0; i < 300; i++) sample(i * 4, 100 + (i % 40)),
    ];
    final summary = aggregator.aggregate(
      samples: samples,
      windowStart: start,
      windowEnd: at(1200),
    );

    expect(summary.sampleCount, 300);
    expect(summary.samples.length, lessThanOrEqualTo(120));
    expect(summary.samples, isNotEmpty);
    expect(
      summary.averageBpm,
      inInclusiveRange(summary.minBpm, summary.maxBpm),
    );
  });

  test('source names use friendly de-duplicated labels', () {
    final summary = aggregator.aggregate(
      samples: [
        sample(0, 120, source: 'com.apple.health', device: 'Watch'),
        sample(10, 125, device: 'Watch'),
        sample(20, 130, device: 'Pixel Watch 2'),
        sample(30, 135),
      ],
      windowStart: start,
      windowEnd: at(120),
    );

    expect(summary.sourceNames, {'Apple Watch', 'Pixel Watch 2'});
  });
}
