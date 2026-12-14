import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/database_provider.dart';
import 'workout_repository.dart';

final workoutRepositoryProvider = Provider<WorkoutRepository>((ref) {
  final db = ref.watch(databaseProvider);
  return WorkoutRepository(db);
});

final dashboardDataProvider = StreamProvider<DashboardData>((ref) {
  final repo = ref.watch(workoutRepositoryProvider);
  return repo.watchDashboard();
});

final goalsProvider = StreamProvider((ref) {
  final repo = ref.watch(workoutRepositoryProvider);
  return repo.watchGoals();
});

final recentSessionsProvider = StreamProvider((ref) {
  final repo = ref.watch(workoutRepositoryProvider);
  return repo.watchRecentSessions();
});

final dailyTotals7Provider = StreamProvider((ref) {
  final repo = ref.watch(workoutRepositoryProvider);
  return repo.watchDailyTotals(days: 7);
});

final vacationPeriodsProvider = StreamProvider((ref) {
  final repo = ref.watch(workoutRepositoryProvider);
  return repo.watchVacationPeriods();
});
