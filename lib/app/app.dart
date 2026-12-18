import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/health/presentation/health_providers.dart';
import '../features/settings/presentation/settings_providers.dart';
import 'bootstrap.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';
import 'theme/theme_mode_provider.dart';

class PushUpApp extends ConsumerWidget {
  const PushUpApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bootstrap = ref.watch(appBootstrapProvider);
    final themeMode = ref.watch(themeModeProvider);

    return bootstrap.when(
      loading: () => MaterialApp(
        title: 'PushUp Tracker',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        home: const _BootstrapScreen(),
      ),
      error: (error, stackTrace) => MaterialApp(
        title: 'PushUp Tracker',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: themeMode,
        home: _BootstrapErrorScreen(
          error: error,
          onRetry: () => ref.invalidate(appBootstrapProvider),
        ),
      ),
      data: (_) {
        final router = ref.watch(routerProvider);
        return _HealthLifecycleListener(
          child: MaterialApp.router(
            title: 'PushUp Tracker',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: themeMode,
            routerConfig: router,
          ),
        );
      },
    );
  }
}

/// Refreshes health connection state and triggers debounced background sync
/// retries when the app returns to the foreground.
class _HealthLifecycleListener extends ConsumerStatefulWidget {
  const _HealthLifecycleListener({required this.child});

  final Widget child;

  @override
  ConsumerState<_HealthLifecycleListener> createState() =>
      _HealthLifecycleListenerState();
}

class _HealthLifecycleListenerState
    extends ConsumerState<_HealthLifecycleListener>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(ref.read(healthConnectionProvider.notifier).refresh());
    if (ref.read(healthEnabledProvider) &&
        ref.read(healthReadHeartRateProvider)) {
      unawaited(ref.read(heartRateSyncControllerProvider).onAppResume());
    }
    if (ref.read(healthEnabledProvider) &&
        ref.read(healthWriteWorkoutsProvider)) {
      unawaited(ref.read(workoutExportControllerProvider).onAppResume());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _BootstrapScreen extends StatelessWidget {
  const _BootstrapScreen();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: colors.primary,
                borderRadius: BorderRadius.circular(28),
              ),
              child: Icon(
                Icons.fitness_center_rounded,
                size: 40,
                color: colors.onPrimary,
              ),
            ),
            const SizedBox(height: 28),
            Text(
              'PUSHUP TRACKER',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(letterSpacing: 2, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: colors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BootstrapErrorScreen extends StatelessWidget {
  const _BootstrapErrorScreen({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.storage_rounded, size: 52, color: colors.error),
                const SizedBox(height: 20),
                Text(
                  'Could not open local storage',
                  style: theme.textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
