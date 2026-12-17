/// A single heart-rate measurement returned by a health platform.
class HeartRateSample {
  const HeartRateSample({
    required this.at,
    required this.bpm,
    this.sourceName,
    this.deviceModel,
    this.uuid,
  });

  final DateTime at;
  final int bpm;
  final String? sourceName;
  final String? deviceModel;
  final String? uuid;

  @override
  bool operator ==(Object other) {
    return other is HeartRateSample &&
        other.at == at &&
        other.bpm == bpm &&
        other.sourceName == sourceName &&
        other.deviceModel == deviceModel &&
        other.uuid == uuid;
  }

  @override
  int get hashCode => Object.hash(at, bpm, sourceName, deviceModel, uuid);

  @override
  String toString() =>
      'HeartRateSample(at: $at, bpm: $bpm, source: $sourceName)';
}

/// Friendly display label for the sample's device or source app.
String friendlyHeartRateSource(HeartRateSample sample) {
  final device = sample.deviceModel?.trim();
  if (device != null && device.isNotEmpty) {
    if (device.toLowerCase() == 'watch') return 'Apple Watch';
    return device;
  }
  final source = sample.sourceName?.trim();
  if (source != null && source.isNotEmpty) {
    final lower = source.toLowerCase();
    if (lower.contains('com.apple.health')) return 'Apple Health';
    if (lower.contains('com.google.android.apps.fitness')) return 'Google Fit';
    return source;
  }
  return 'Unknown source';
}
