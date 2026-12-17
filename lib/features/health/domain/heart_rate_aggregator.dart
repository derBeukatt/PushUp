import 'dart:math' as math;

import 'heart_rate_sample.dart';
import 'heart_rate_summary.dart';

/// Pure heart-rate aggregation for one workout window.
///
/// Rules (see Health_Integration_Plan.md §8.3):
/// 1. Drop implausible BPM values outside 30–240.
/// 2. Keep only samples inside the exact workout window.
/// 3. Deduplicate by `(uuid, timestamp)` when a UUID exists, otherwise by
///    `(sourceName, timestamp, bpm)`.
/// 4. Sort by timestamp.
/// 5. Compute min/max, a time-weighted average with gaps capped at 60s, the
///    union coverage capped at the workout duration, and a confidence level.
/// 6. Downsample to at most 120 points for storage/charting.
class HeartRateAggregator {
  const HeartRateAggregator({
    this.maxStoredSamples = 120,
    this.maxGap = const Duration(seconds: 60),
    this.minBpm = 30,
    this.maxBpm = 240,
  });

  final int maxStoredSamples;
  final Duration maxGap;
  final int minBpm;
  final int maxBpm;

  HeartRateSummary aggregate({
    required List<HeartRateSample> samples,
    required DateTime windowStart,
    required DateTime windowEnd,
  }) {
    final workoutDuration = windowEnd.isAfter(windowStart)
        ? windowEnd.difference(windowStart)
        : Duration.zero;

    // 1 + 2: plausibility and exact-window filtering.
    final filtered = samples.where((sample) {
      if (sample.bpm < minBpm || sample.bpm > maxBpm) return false;
      if (sample.at.isBefore(windowStart)) return false;
      if (sample.at.isAfter(windowEnd)) return false;
      return true;
    });

    // 3: deduplicate, keeping the first occurrence.
    final seen = <String>{};
    final unique = <HeartRateSample>[];
    for (final sample in filtered) {
      final uuid = sample.uuid?.trim();
      final key = (uuid != null && uuid.isNotEmpty)
          ? 'u:$uuid:${sample.at.microsecondsSinceEpoch}'
          : 's:${sample.sourceName ?? ''}:'
                '${sample.at.microsecondsSinceEpoch}:${sample.bpm}';
      if (seen.add(key)) unique.add(sample);
    }

    // 4: chronological order.
    unique.sort((a, b) => a.at.compareTo(b.at));

    if (unique.isEmpty) {
      return const HeartRateSummary(
        averageBpm: 0,
        minBpm: 0,
        maxBpm: 0,
        sampleCount: 0,
        coverage: Duration.zero,
        samples: [],
        sourceNames: {},
        confidence: HeartRateConfidence.low,
      );
    }

    var minBpmValue = unique.first.bpm;
    var maxBpmValue = unique.first.bpm;
    for (final sample in unique) {
      if (sample.bpm < minBpmValue) minBpmValue = sample.bpm;
      if (sample.bpm > maxBpmValue) maxBpmValue = sample.bpm;
    }

    // 5: time-weighted average and covered intervals.
    final windowEndUs = windowEnd.microsecondsSinceEpoch;
    final maxGapUs = maxGap.inMicroseconds;
    var weightedSum = 0.0;
    var totalWeightUs = 0;
    final intervals = <(int, int)>[];

    for (var i = 0; i < unique.length; i++) {
      final sample = unique[i];
      final startUs = sample.at.microsecondsSinceEpoch;
      final nextUs = i + 1 < unique.length
          ? unique[i + 1].at.microsecondsSinceEpoch
          : windowEndUs;
      final intervalEndUs = math.min(
        math.min(nextUs, startUs + maxGapUs),
        windowEndUs,
      );
      final weightUs = math.max(0, intervalEndUs - startUs);
      if (weightUs <= 0) continue;
      weightedSum += sample.bpm * weightUs;
      totalWeightUs += weightUs;
      intervals.add((startUs, intervalEndUs));
    }

    final int averageBpm;
    final Duration coverage;
    if (totalWeightUs == 0) {
      // Blocked/edge samples (or a zero-length window): use a plain average.
      final sum = unique.fold<int>(0, (sum, sample) => sum + sample.bpm);
      averageBpm = (sum / unique.length).round();
      coverage = Duration.zero;
    } else {
      averageBpm = (weightedSum / totalWeightUs).round();

      var coveredUs = 0;
      var currentStart = intervals.first.$1;
      var currentEnd = intervals.first.$2;
      for (var i = 1; i < intervals.length; i++) {
        final (start, end) = intervals[i];
        if (start > currentEnd) {
          coveredUs += currentEnd - currentStart;
          currentStart = start;
          currentEnd = end;
        } else if (end > currentEnd) {
          currentEnd = end;
        }
      }
      coveredUs += currentEnd - currentStart;

      final workoutDurationUs = workoutDuration.inMicroseconds;
      if (workoutDurationUs > 0 && coveredUs > workoutDurationUs) {
        coveredUs = workoutDurationUs;
      }
      coverage = Duration(microseconds: coveredUs);
    }

    final sourceNames = <String>{};
    for (final sample in unique) {
      final hasSource =
          (sample.sourceName?.trim().isNotEmpty ?? false) ||
          (sample.deviceModel?.trim().isNotEmpty ?? false);
      if (hasSource) sourceNames.add(friendlyHeartRateSource(sample));
    }

    // 6: summary values are computed before downsampling.
    final confidence = confidenceFor(
      sampleCount: unique.length,
      coverage: coverage,
      workoutDuration: workoutDuration,
    );

    return HeartRateSummary(
      averageBpm: averageBpm,
      minBpm: minBpmValue,
      maxBpm: maxBpmValue,
      sampleCount: unique.length,
      coverage: coverage,
      samples: _downsample(unique),
      sourceNames: sourceNames,
      confidence: confidence,
    );
  }

  /// Confidence thresholds shared by the aggregator and stored-summary mapper.
  static HeartRateConfidence confidenceFor({
    required int sampleCount,
    required Duration coverage,
    required Duration workoutDuration,
  }) {
    if (sampleCount <= 0 || workoutDuration <= Duration.zero) {
      return HeartRateConfidence.low;
    }
    final workoutUs = workoutDuration.inMicroseconds;
    final ratio = coverage.inMicroseconds / workoutUs;
    if (sampleCount >= 10 && ratio >= 0.5) return HeartRateConfidence.high;
    if (sampleCount >= 3 && ratio >= 0.2) return HeartRateConfidence.medium;
    return HeartRateConfidence.low;
  }

  List<HeartRateSample> _downsample(List<HeartRateSample> sorted) {
    if (sorted.length <= maxStoredSamples) return List.unmodifiable(sorted);
    final chunkSize = (sorted.length / maxStoredSamples).ceil();
    final result = <HeartRateSample>[];
    for (var start = 0; start < sorted.length; start += chunkSize) {
      final end = math.min(start + chunkSize, sorted.length);
      final chunk = sorted.sublist(start, end);
      final sum = chunk.fold<int>(0, (sum, sample) => sum + sample.bpm);
      final average = (sum / chunk.length).round();
      final middle = chunk[chunk.length ~/ 2];
      result.add(
        HeartRateSample(
          at: middle.at,
          bpm: average,
          sourceName: middle.sourceName,
          deviceModel: middle.deviceModel,
          uuid: middle.uuid,
        ),
      );
    }
    return List.unmodifiable(result);
  }
}
