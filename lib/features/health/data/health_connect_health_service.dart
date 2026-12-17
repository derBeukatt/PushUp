import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../domain/health_availability.dart';
import '../domain/health_provider_kind.dart';
import '../domain/health_read_access.dart';
import 'health_plugin_service_base.dart';

/// Health Connect adapter (Android).
class HealthConnectHealthService extends HealthPluginServiceBase {
  HealthConnectHealthService(super.health);

  @override
  HealthProviderKind get kind => HealthProviderKind.healthConnect;

  @override
  Future<HealthAvailability> checkAvailability() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return HealthAvailability.unsupportedOs;
    }
    try {
      final status = await health.getHealthConnectSdkStatus();
      return switch (status) {
        HealthConnectSdkStatus.sdkAvailable => HealthAvailability.available,
        HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired =>
          HealthAvailability.needsUpdate,
        HealthConnectSdkStatus.sdkUnavailable =>
          HealthAvailability.unsupportedDevice,
        null => HealthAvailability.unavailable,
      };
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
      await health.requestAuthorization(types, permissions: permissions);
      // requestAuthorization returns true if at least one permission was
      // granted, so verify the type we care about explicitly.
      final granted = await health.hasPermissions([HealthDataType.HEART_RATE]);
      if (granted == null) return HealthReadAccess.unknown;
      return granted ? HealthReadAccess.granted : HealthReadAccess.denied;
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
        activityType: HealthWorkoutActivityType.CALISTHENICS,
        start: start,
        end: end,
        title: 'Push-up workout',
        clientRecordId: sessionId,
        clientRecordVersion: 1,
      );
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> installHealthConnect() async {
    try {
      await health.installHealthConnect();
    } catch (_) {
      // Best effort; the user can install from the store manually.
    }
  }

  @override
  Uri get settingsUri =>
      Uri.parse('market://details?id=com.google.android.apps.healthdata');

  @override
  Uri? get fallbackSettingsUri => Uri.parse(
    'https://play.google.com/store/apps/details'
    '?id=com.google.android.apps.healthdata',
  );
}
