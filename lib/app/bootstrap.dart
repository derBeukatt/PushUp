import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/db/database_provider.dart';
import '../data/repositories/workout_repository_provider.dart';
import '../features/health/presentation/health_providers.dart';
import '../features/settings/presentation/settings_providers.dart';

/// Opens the local database and runs any pending migrations before the router
/// is shown. Failing here means the app cannot safely persist workouts, so the
/// bootstrap screen offers an explicit retry.
final appBootstrapProvider = FutureProvider<void>((ref) async {
  final database = ref.watch(databaseProvider);
  await database.customSelect('SELECT 1').get();
  final repo = ref.read(workoutRepositoryProvider);
  await repo.ensureDefaults();
  await ref.read(settingsBootstrapProvider.future);

  // Foreground-only health retries: never block startup or show prompts.
  if (ref.read(healthEnabledProvider) &&
      ref.read(healthReadHeartRateProvider)) {
    unawaited(ref.read(heartRateSyncControllerProvider).onAppStartup());
  }
  if (ref.read(healthEnabledProvider) &&
      ref.read(healthWriteWorkoutsProvider)) {
    unawaited(ref.read(workoutExportControllerProvider).onAppStartup());
  }
});
