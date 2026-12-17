import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health/health.dart';
import 'package:pushup_tracker/features/health/data/health_plugin_service_base.dart';
import 'package:pushup_tracker/features/health/data/health_service.dart';

void main() {
  group('mapHeartRateReadError', () {
    test('maps permission denied', () {
      final result = mapHeartRateReadError(
        HealthException(
          HealthDataType.HEART_RATE,
          'denied',
          errorCode: HealthErrorCode.permissionDenied,
        ),
      );
      expect(result.status, HeartRateReadStatus.permissionDenied);
    });

    test('maps device locked', () {
      final result = mapHeartRateReadError(
        HealthException(
          HealthDataType.HEART_RATE,
          'locked',
          errorCode: HealthErrorCode.deviceLocked,
        ),
      );
      expect(result.status, HeartRateReadStatus.deviceLocked);
      expect(result.message, contains('Unlock'));
    });

    test('maps unsupported to unavailable', () {
      final result = mapHeartRateReadError(
        HealthException(
          HealthDataType.HEART_RATE,
          'nope',
          errorCode: HealthErrorCode.notSupported,
        ),
      );
      expect(result.status, HeartRateReadStatus.unavailable);
    });

    test('maps missing plugin to unavailable', () {
      final result = mapHeartRateReadError(MissingPluginException());
      expect(result.status, HeartRateReadStatus.unavailable);
    });

    test('maps raw platform exception to error without leaking code', () {
      final result = mapHeartRateReadError(
        PlatformException(code: 'WHATEVER', message: 'raw platform text'),
      );
      expect(result.status, HeartRateReadStatus.error);
      expect(result.message, isNot(contains('WHATEVER')));
    });
  });
}
