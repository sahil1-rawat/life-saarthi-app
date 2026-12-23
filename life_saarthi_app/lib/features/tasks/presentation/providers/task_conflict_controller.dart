import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/task_conflict_comparison.dart';
import '../../data/models/task_sync_conflict.dart';
import '../../data/repositories/remote_task_repository.dart';
import '../../data/repositories/task_conflict_resolution_repository.dart';
import '../../data/repositories/task_sync_conflict_repository.dart';
import '../../data/services/task_conflict_comparison_service.dart';
import 'task_notifier.dart';
import 'task_repository_provider.dart';
import 'task_sync_controller.dart';
import 'task_sync_status_provider.dart';

// Owned by the independent authenticated ProviderContainer. UserSession must
// explicitly close and await this controller before disposing the container.
final taskConflictControllerProvider = Provider<TaskConflictController>((ref) {
  final session = ref.read(taskSyncSessionProvider);
  final db = ref.read(databaseProvider);
  final changes = ref.read(taskLocalChangesProvider);
  final auth = FirebaseAuth.instance;
  // Shutdown boundary: the shared session lifecycle instance gates the
  // conflict repository's database operations (QA-C09 Phase 2). The session
  // container overrides this provider with the same instance UserSession
  // closes, so no admission bypass exists in production.
  final lifecycle = ref.watch(userSessionLifecycleProvider);
  final local = TaskSyncConflictRepository(
    databaseService: db,
    isSessionClosing: () => lifecycle.isClosing,
  );
  final remote = RemoteTaskRepository(
    userId: session.userId,
    firestore: FirebaseFirestore.instance,
  );
  final controller = TaskConflictController(
    conflictRepository: local,
    remoteRepository: remote,
    isSessionActive: () {
      final user = auth.currentUser;
      return ref.mounted &&
          !session.engine.isStopped &&
          user != null &&
          user.uid == session.userId &&
          user.emailVerified;
    },
    notifyLocalChange: changes.notify,
    refreshLocalTasks: () async {
      if (!ref.mounted || session.engine.isStopped) return;
      try {
        await ref.read(taskNotifierProvider.notifier).refreshTasks();
      } finally {
        if (ref.mounted) ref.invalidate(taskSyncStatusProvider);
      }
    },
  );
  ref.onDispose(() {
    unawaited(controller.close());
  });
  return controller;
});

class TaskConflictController {
  TaskConflictController({
    required TaskSyncConflictRepository conflictRepository,
    required RemoteTaskRepository remoteRepository,
    required bool Function() isSessionActive,
    required void Function() notifyLocalChange,
    required Future<void> Function() refreshLocalTasks,
  }) : _conflicts = conflictRepository,
       _remote = remoteRepository,
       _comparison = TaskConflictComparisonService(
         conflictRepository: conflictRepository,
         remoteRepository: remoteRepository,
       ),
       _resolution = TaskConflictResolutionRepository(
         conflictRepository: conflictRepository,
       ),
       _isSessionActive = isSessionActive,
       _notifyLocalChange = notifyLocalChange,
       _refreshLocalTasks = refreshLocalTasks;

  final TaskSyncConflictRepository _conflicts;
  final RemoteTaskRepository _remote;
  final TaskConflictComparisonService _comparison;
  final TaskConflictResolutionRepository _resolution;
  final bool Function() _isSessionActive;
  final void Function() _notifyLocalChange;
  final Future<void> Function() _refreshLocalTasks;
  final Set<Future<void>> _operations = {};
  bool _closed = false;
  bool _resolving = false;
  Future<void>? _closeFuture;

  bool get _active => !_closed && _isSessionActive();
  void _ensureActive() {
    if (!_active) throw StateError('Conflict session is closed.');
  }

  // Register work before starting it. Errors remain visible to the caller;
  // the separate settlement Future never fails during shutdown.
  Future<T> _track<T>(Future<T> Function() body) {
    if (!_active) {
      return Future<T>.error(StateError('Conflict session is closed.'));
    }
    final operation = Future<T>.microtask(() async {
      _ensureActive();
      return body();
    });
    late final Future<void> settled;
    settled = operation
        .then<void>((_) {}, onError: (Object error, StackTrace stack) {})
        .whenComplete(() {
          _operations.remove(settled);
        });
    _operations.add(settled);
    return operation;
  }

  Future<List<TaskSyncConflict>> getConflicts() => _track(() async {
    final conflicts = await _conflicts.getConflicts();
    _ensureActive();
    return conflicts;
  });

  Future<TaskConflictComparison> fetchComparison(TaskSyncConflict conflict) =>
      _track(() async {
        final comparison = await _comparison.fetchComparison(
          taskId: conflict.taskId,
          expectedMutationId: conflict.mutationId,
        );
        _ensureActive();
        return comparison;
      });

  Future<TaskConflictResolutionResult> resolve(
    TaskConflictComparison reviewed,
    TaskConflictResolution resolution,
  ) {
    return _track(() async {
      if (_resolving) throw StateError('Another resolution is in progress.');
      _resolving = true;
      try {
        if (!reviewed.allowsResolution(resolution)) {
          throw StateError('Resolution is not allowed.');
        }
        final fresh = await _remote.fetchTask(reviewed.taskId);
        _ensureActive();
        final result = await _resolution.resolve(
          reviewed: reviewed,
          resolution: resolution,
          freshCloud: fresh,
          ensureActive: _ensureActive,
        );
        // Commit has succeeded. Do not report a failed resolution if only
        // the subsequent notification or local UI refresh fails.
        if (_active) {
          try {
            // Also request a pull for useCloud (no new outbox operation).
            _notifyLocalChange();
            await _refreshLocalTasks();
          } catch (error, stackTrace) {
            // The committed data is safe; surface a separate warning in UI.
            return TaskConflictResolutionResultWithRefreshWarning(
              result,
              error,
              stackTrace,
            );
          }
        }
        return result;
      } finally {
        _resolving = false;
      }
    });
  }

  Future<void> close() {
    _closed = true;
    return _closeFuture ??= Future.wait<void>(
      _operations.toList(),
    ).then<void>((_) {});
  }
}

class TaskConflictResolutionResultWithRefreshWarning
    extends TaskConflictResolutionResult {
  TaskConflictResolutionResultWithRefreshWarning(
    TaskConflictResolutionResult result,
    this.error,
    this.stackTrace,
  ) : super(
        taskId: result.taskId,
        resolution: result.resolution,
        queuedOperations: result.queuedOperations,
        newTaskId: result.newTaskId,
      );
  final Object error;
  final StackTrace stackTrace;
}
