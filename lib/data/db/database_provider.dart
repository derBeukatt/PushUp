import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// The single local database instance for the app.
///
/// The provider is kept alive for the lifetime of the app and closes the
/// database when the provider container is disposed.
final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(database.close);
  return database;
});
