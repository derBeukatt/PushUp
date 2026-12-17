import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health/health.dart';

import '../domain/health_provider_kind.dart';
import 'health_connect_health_service.dart';
import 'health_kit_health_service.dart';
import 'health_service.dart';
import 'unavailable_health_service.dart';

/// Chooses the platform adapter. The UI never branches on `Platform`.
final healthServiceProvider = Provider<HealthService>((ref) {
  if (kIsWeb) {
    return const UnavailableHealthService(kind: HealthProviderKind.unsupported);
  }

  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => HealthKitHealthService(Health()),
    TargetPlatform.android => HealthConnectHealthService(Health()),
    _ => const UnavailableHealthService(kind: HealthProviderKind.unsupported),
  };
});
