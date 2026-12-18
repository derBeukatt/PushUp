// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import '../../../domain/models/workout_session_record.dart';
import '../domain/heart_rate_sync_policy.dart';
import '../domain/workout_export_status.dart';
import 'health_service.dart';
import 'workout_export_repository.dart';

/// Foreground orchestration for the optional workout-export toggle.
///
/// Writes are keyed by the saved session id (`clientRecordId` on Android and
/// `syncIdentifier` on iOS), so a retry replaces/matches the same platform
/// record instead of creating a duplicate. Locally a `written` row is never
/// processed again.
class WorkoutExportController {
  WorkoutExportController({
    required WorkoutExportRepository repository,
    required HealthService healthService,
    required bool Function() isEnabled,
    required bool Function() writeWorkouts,
    DateTime Function()? now,
    HeartRateSyncPolicy policy = const HeartRateSyncPolicy(),
    void Function(DateTime at)? onExported,
  }) : _repository = repository,
       _healthService = healthService,
       _isEnabled = isEnabled,
       _writeWorkouts = writeWorkouts,
       _now = now ?? DateTime.now,
       _policy = policy,
       _onExported = onExported;

  final WorkoutExportRepository _repository;
  final HealthService _healthService;
  final bool Function() _isEnabled;
  final bool Function() _writeWorkouts;
  final DateTime Function() _now;
  final HeartRateSyncPolicy _policy;
  final void Function(DateTime at)? _onExported;

  Future<void> _queueTail = Future.value();
  DateTime? _lastResumeTriggerAt;

  bool get _shouldExport => _isEnabled() && _writeWorkouts();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final previous = _queueTail;
    final gate = Completer<void>();
    _queueTail = gate.future;
    return previous.then((_) async {
      try {
        return await action();
      } finally {
        if (!gate.isCompleted) gate.complete();
      }
    });
  }

  /// Queues a newly completed workout for export and attempts the write
  /// immediately. Callers must not await this on the completion path.
  Future<bool> enqueue(SavedWorkoutSession session) async {
    if (!_shouldExport) return false;
    await _repository.markPending(session);
    return _serialized(() async {
      await _exportSession(
        session.id,
        startedAt: session.startedAt,
        endedAt: session.endedAt,
      );
      final entry = await _repository.getEntry(session.id);
      return entry?.status.isWritten ?? false;
    });
  }

  /// Retries pending/failed exports whose backoff has elapsed.
  Future<int> processDue({DateTime? now}) async {
    if (!_shouldExport) return 0;
    final at = now ?? _now();
    return _serialized(() async {
      final due = await _repository.findDue(
        now: at,
        limit: _policy.defaultBatchSize,
      );
      var processed = 0;
      for (final item in due) {
        await _exportSession(
          item.sessionId,
          startedAt: item.startedAt,
          endedAt: item.endedAt,
        );
        processed++;
      }
      return processed;
    });
  }

  /// App-resume trigger, debounced to at most once per policy interval.
  Future<void> onAppResume({DateTime? now}) async {
    if (!_shouldExport) return;
    final at = now ?? _now();
    final last = _lastResumeTriggerAt;
    if (last != null && at.difference(last) < _policy.resumeDebounce) {
      return;
    }
    _lastResumeTriggerAt = at;
    await processDue(now: at);
  }

  /// Startup/foreground trigger: only rows explicitly queued for export are
  /// retried; workouts completed before the toggle was enabled are untouched.
  Future<void> onAppStartup({DateTime? now}) async {
    if (!_shouldExport) return;
    await processDue(now: now);
  }

  Future<void> _ensureConfigured() async {
    try {
      await _healthService.configure();
    } catch (_) {
      // Best effort; the write method reports platform failures.
    }
  }

  Future<void> _exportSession(
    String sessionId, {
    required DateTime startedAt,
    required DateTime endedAt,
  }) async {
    final existing = await _repository.getEntry(sessionId);
    if (existing?.status.isWritten == true) return;
    if (!_shouldExport) return;
    if (!startedAt.isBefore(endedAt)) {
      await _repository.markSkipped(sessionId);
      return;
    }

    await _ensureConfigured();

    var written = false;
    try {
      written = await _healthService.writeWorkout(
        start: startedAt,
        end: endedAt,
        sessionId: sessionId,
      );
    } catch (_) {
      written = false;
    }

    if (written) {
      await _repository.markWritten(sessionId);
      _onExported?.call(_now());
      return;
    }

    final attempts = (existing?.attempts ?? 0) + 1;
    final nextAttemptAt = _policy.nextTransientAttempt(
      now: _now(),
      attempt: attempts,
    );
    await _repository.markFailure(
      sessionId,
      'Could not save workout to the health platform.',
      nextAttemptAt: nextAttemptAt,
      attempts: attempts,
    );
  }
}
