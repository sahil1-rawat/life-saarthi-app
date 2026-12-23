import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../../../core/services/database_service.dart';
import '../repositories/remote_task_repository.dart';
import '../repositories/task_cloud_apply_repository.dart';
import '../repositories/task_sync_queue_repository.dart';
import 'task_sync_engine.dart';
import 'task_delta_pull_service.dart';

class TaskSyncSession {
  TaskSyncSession._({
    required this.userId,
    required this.engine,
    required Completer<void> lease,
  }) : _lease = lease;

  // Prevent overlapping synchronization sessions
  // for the same Firebase UID.
  static final Map<String, Completer<void>> _activeSessions = {};
  Future<TaskSyncResult>? _activeManualSync;
  final String userId;
  final TaskSyncEngine engine;
  final Completer<void> _lease;

  Future<void>? _closeFuture;

  // =========================================
  // INITIALIZE SESSION
  // =========================================
  // =========================================
  // MANUAL SYNCHRONIZATION
  // =========================================

  Future<TaskSyncResult> syncNow({
    required Future<void> Function() refreshLocalTasks,
    bool forcePull = true,
  }) {
    if (engine.isStopped) {
      return Future<TaskSyncResult>.error(
        StateError('Synchronization session is closed.'),
      );
    }

    return _activeManualSync ??= _runManualSync(refreshLocalTasks, forcePull)
        .whenComplete(() {
          _activeManualSync = null;
        });
  }

  Future<TaskSyncResult> _runManualSync(
    Future<void> Function() refreshLocalTasks,
    bool forcePull,
  ) async {
    final result = await engine.sync(forcePull: forcePull);

    if (!engine.isStopped && result.status != TaskSyncStatus.stopped) {
      await refreshLocalTasks();
    }

    return result;
  }

  static Future<TaskSyncSession> open({
    required String userId,
    required DatabaseService databaseService,
    bool Function()? isSessionClosing,
  }) async {
    final firebaseAuth = FirebaseAuth.instance;

    // Wait for an older session of this UID
    // to finish its complete shutdown.
    while (true) {
      final previousSession = _activeSessions[userId];

      if (previousSession == null) {
        break;
      }

      await previousSession.future;
    }

    final user = firebaseAuth.currentUser;

    if (user == null || user.uid != userId || !user.emailVerified) {
      throw StateError('Cannot initialize synchronization for this session.');
    }

    final lease = Completer<void>();

    _activeSessions[userId] = lease;

    try {
      final queueRepository = TaskSyncQueueRepository(
        databaseService: databaseService,
        isSessionClosing: isSessionClosing,
      );

      final remoteRepository = RemoteTaskRepository(
        userId: userId,
        firestore: FirebaseFirestore.instance,
      );

      final cloudApplyRepository = TaskCloudApplyRepository(
        databaseService: databaseService,
        isSessionClosing: isSessionClosing,
      );

      final engine = TaskSyncEngine(
        userId: userId,
        firebaseAuth: firebaseAuth,
        queueRepository: queueRepository,
        remoteRepository: remoteRepository,
        deltaPullService: TaskDeltaPullService(
          databaseService: databaseService,
          cloudApplyRepository: cloudApplyRepository,
          fetchPage: remoteRepository.fetchTasksPage,
          fetchTask: remoteRepository.fetchTask,
        ),
      );

      return TaskSyncSession._(userId: userId, engine: engine, lease: lease);
    } catch (_) {
      _activeSessions.remove(userId);

      lease.complete();

      rethrow;
    }
  }

  // =========================================
  // CLOSE SESSION
  // =========================================

  Future<void> close({required Future<void> Function() afterStop}) {
    return _closeFuture ??= _close(afterStop);
  }

  Future<void> _close(Future<void> Function() afterStop) async {
    try {
      await engine.stop();

      final activeManualSync = _activeManualSync;

      if (activeManualSync != null) {
        try {
          await activeManualSync;
        } catch (_) {
          // The synchronization controller handles
          // the original operation error.
        }
      }
    } finally {
      try {
        await afterStop();
      } finally {
        if (identical(_activeSessions[userId], _lease)) {
          _activeSessions.remove(userId);
        }

        if (!_lease.isCompleted) {
          _lease.complete();
        }
      }
    }
  }
}
