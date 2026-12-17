import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/heart_rate_sample.dart';
import 'health_service.dart';

/// Shared implementation for the two `package:health` adapters.
///
/// Keeps the read window, sample conversion, error mapping, and settings
/// launch behavior identical across platforms.
abstract class HealthPluginServiceBase implements HealthService {
  HealthPluginServiceBase(this.health);

  final Health health;
  bool _configured = false;

  static const _queryPadding = Duration(minutes: 2);

  @override
  Future<void> configure() async {
    if (_configured) return;
    await health.configure();
    _configured = true;
  }

  @override
  Future<HeartRateReadResult> readHeartRate({
    required DateTime start,
    required DateTime end,
  }) async {
    try {
      final points = await health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: start.subtract(_queryPadding),
        endTime: end.add(_queryPadding),
      );

      final samples = <HeartRateSample>[];
      for (final point in points) {
        final value = point.value;
        if (value is! NumericHealthValue) continue;
        final at = point.dateFrom;
        if (at.isBefore(start) || at.isAfter(end)) continue;
        samples.add(
          HeartRateSample(
            at: at,
            bpm: value.numericValue.round(),
            sourceName: point.sourceName.isEmpty ? null : point.sourceName,
            deviceModel: point.deviceModel,
            uuid: point.uuid.isEmpty ? null : point.uuid,
          ),
        );
      }

      if (samples.isEmpty) {
        return const HeartRateReadResult(status: HeartRateReadStatus.noData);
      }
      return HeartRateReadResult(
        status: HeartRateReadStatus.success,
        samples: samples,
      );
    } catch (error) {
      return mapHeartRateReadError(error);
    }
  }

  @override
  Future<DateTime?> latestHeartRateTimestamp() async {
    try {
      final now = DateTime.now();
      final points = await health.getHealthDataFromTypes(
        types: [HealthDataType.HEART_RATE],
        startTime: now.subtract(const Duration(days: 30)),
        endTime: now,
        limit: 1,
      );
      if (points.isEmpty) return null;
      return points.first.dateFrom;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> openSystemSettings() async {
    try {
      final uri = settingsUri;
      final fallback = fallbackSettingsUri;
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && fallback != null) {
        await launchUrl(fallback, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      // Opening settings is best-effort; the UI still shows guidance text.
    }
  }

  Uri get settingsUri;

  Uri? get fallbackSettingsUri => null;
}

/// Convert plugin/platform errors into a domain result. No raw exception text
/// is exposed to the UI.
HeartRateReadResult mapHeartRateReadError(Object error) {
  if (error is HealthPlatformException) {
    return _resultForCode(error.errorCode, error.cause);
  }
  if (error is HealthException) {
    return _resultForCode(error.errorCode, error.cause);
  }
  if (error is UnsupportedError) {
    return const HeartRateReadResult(
      status: HeartRateReadStatus.unavailable,
      message: 'Health data is not available on this device.',
    );
  }
  if (error is MissingPluginException) {
    return const HeartRateReadResult(
      status: HeartRateReadStatus.unavailable,
      message: 'The health integration is not available in this build.',
    );
  }
  if (error is PlatformException) {
    return HeartRateReadResult(
      status: HeartRateReadStatus.error,
      message: error.message ?? 'The health platform returned an error.',
    );
  }
  if (error is ArgumentError) {
    return const HeartRateReadResult(
      status: HeartRateReadStatus.error,
      message: 'The health request was invalid.',
    );
  }
  return const HeartRateReadResult(
    status: HeartRateReadStatus.error,
    message: 'Could not read heart rate right now.',
  );
}

HeartRateReadResult _resultForCode(HealthErrorCode code, String? cause) {
  return switch (code) {
    HealthErrorCode.permissionDenied => const HeartRateReadResult(
      status: HeartRateReadStatus.permissionDenied,
      message: 'Heart-rate access is not granted.',
    ),
    HealthErrorCode.deviceLocked => const HeartRateReadResult(
      status: HeartRateReadStatus.deviceLocked,
      message: 'Unlock your iPhone and try again.',
    ),
    HealthErrorCode.notSupported => const HeartRateReadResult(
      status: HeartRateReadStatus.unavailable,
      message: 'Heart rate is not available on this device.',
    ),
    HealthErrorCode.rateLimitExceeded => const HeartRateReadResult(
      status: HeartRateReadStatus.error,
      message: 'The health platform is busy. Try again later.',
    ),
    HealthErrorCode.unavailable => const HeartRateReadResult(
      status: HeartRateReadStatus.error,
      message: 'The health platform is temporarily unavailable.',
    ),
    _ => HeartRateReadResult(
      status: HeartRateReadStatus.error,
      message: cause?.isNotEmpty == true
          ? 'Could not read heart rate: $cause'
          : 'Could not read heart rate right now.',
    ),
  };
}
