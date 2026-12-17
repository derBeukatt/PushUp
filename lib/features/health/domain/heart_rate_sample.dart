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
