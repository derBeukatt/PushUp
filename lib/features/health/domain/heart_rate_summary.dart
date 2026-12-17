import 'heart_rate_sample.dart';

/// How reliable the heart-rate summary is, based on sample density.
enum HeartRateConfidence { high, medium, low }

/// The persisted and displayed form of a workout's heart-rate data.
class HeartRateSummary {
  const HeartRateSummary({
    required this.averageBpm,
    required this.minBpm,
    required this.maxBpm,
    required this.sampleCount,
    required this.coverage,
    required this.samples,
    required this.sourceNames,
    required this.confidence,
  });

  final int averageBpm;
  final int minBpm;
  final int maxBpm;
  final int sampleCount;
  final Duration coverage;

  /// Downsampled series for charting and sparklines.
  final List<HeartRateSample> samples;
  final Set<String> sourceNames;
  final HeartRateConfidence confidence;

  bool get isEmpty => sampleCount == 0;

  @override
  String toString() =>
      'HeartRateSummary(avg: $averageBpm, min: $minBpm, max: $maxBpm, '
      'samples: $sampleCount, coverage: $coverage, '
      'confidence: $confidence)';
}
