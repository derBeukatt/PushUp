import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../domain/health_availability.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import 'health_plugin_service_base.dart';

/// HealthKit adapter (iOS).
class HealthKitHealthService extends HealthPluginServiceBase {
  HealthKitHealthService(super.health);

  @override
  HealthProviderKind get kind => HealthProviderKind.appleHealth;

  @override
  Future<HealthAvailability> checkAvailability() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
      return HealthAvailability.unsupportedOs;
    }
    try {
      await configure();
      return HealthAvailability.available;
    } catch (_) {
      return HealthAvailability.unavailable;
    }
  }

  @override
  Future<HealthReadAccess> checkReadAccess() async {
    try {
      await configure();
      final granted = await health.hasPermissions([HealthDataType.HEART_RATE]);
      if (granted == null) return HealthReadAccess.unknown;
      return granted ? HealthReadAccess.granted : HealthReadAccess.denied;
    } catch (_) {
      return HealthReadAccess.unknown;
    }
  }

  @override
  Future<bool?> hasWorkoutWriteAccess() async {
    try {
      await configure();
      return await health.hasPermissions(
        [HealthDataType.WORKOUT],
        permissions: [HealthDataAccess.READ_WRITE],
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<HealthReadAccess> requestReadAccess({
    required bool includeWorkoutWrite,
  }) async {
    final types = [
      HealthDataType.HEART_RATE,
      if (includeWorkoutWrite) HealthDataType.WORKOUT,
    ];
    final permissions = [
      HealthDataAccess.READ,
      if (includeWorkoutWrite) HealthDataAccess.READ_WRITE,
    ];

    try {
      await configure();
      // Tells us whether the sheet will appear. HealthKit never reveals read
      // grant state, so the result is only used to avoid surprising prompts.
      try {
        await health.getRequestStatusForAuthorization(
          types,
          permissions: permissions,
        );
      } catch (_) {
        // Continue to the request; HealthKit may still be able to show it.
      }
      final completed = await health.requestAuthorization(
        types,
        permissions: permissions,
      );
      // On iOS true means "HealthKit handled the request", not "granted".
      return completed ? HealthReadAccess.requested : HealthReadAccess.denied;
    } catch (_) {
      return HealthReadAccess.denied;
    }
  }

  @override
  Future<bool> writeWorkout({
    required DateTime start,
    required DateTime end,
    required String sessionId,
  }) async {
    try {
      await configure();
      return await health.writeWorkoutData(
        activityType: HealthWorkoutActivityType.FUNCTIONAL_STRENGTH_TRAINING,
        start: start,
        end: end,
        title: 'Push-up workout',
        metadata: WorkoutMetadata(syncIdentifier: sessionId, syncVersion: 1),
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> installHealthConnect() async {}

  @override
  Uri get settingsUri => Uri.parse('x-apple-health://');

  @override
  Uri? get fallbackSettingsUri => Uri.parse('app-settings:');
}
