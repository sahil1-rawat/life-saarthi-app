import 'package:firebase_auth/firebase_auth.dart';

import '../repositories/remote_task_repository.dart';
import '../repositories/task_cloud_apply_repository.dart';
import '../repositories/task_sync_queue_repository.dart';
import 'task_delta_pull_service.dart';

enum TaskSyncStatus { completed, incomplete, retryLater, blocked, stopped }

class TaskSyncResult {
  const TaskSyncResult({
    required this.status,
    required this.uploadedCount,
    required this.pendingCount,
    required this.conflictCount,
    this.downloadResult,
    this.errorCode,
    this.retryAfter,
    this.hasMoreWork = false,
    this.downloadSkipped = false,
  });

  final TaskSyncStatus status;

  final int uploadedCount;
  final int pendingCount;
  final int conflictCount;

  final CloudApplyResult? downloadResult;

  final String? errorCode;
  final Duration? retryAfter;

  // Whether another eligible upload batch remains
  // after a successful synchronization cycle.
  final bool hasMoreWork;
  final bool downloadSkipped;

  bool get hasLocalChanges => downloadResult?.hasChanges ?? false;

  bool get isFullySynced =>
      status == TaskSyncStatus.completed &&
      !downloadSkipped &&
      pendingCount == 0 &&
      conflictCount == 0;
}

class TaskSyncEngine {
  TaskSyncEngine({
    required String userId,
    required FirebaseAuth firebaseAuth,
    required TaskSyncQueueRepository queueRepository,
    required RemoteTaskRepository remoteRepository,
    required TaskDeltaPullService deltaPullService,
  }) : _userId = userId,
       _firebaseAuth = firebaseAuth,
       _queueRepository = queueRepository,
       _remoteRepository = remoteRepository,
       _deltaPullService = deltaPullService;

  static const int _maxMutationsPerCycle = 50;

  final String _userId;
  final FirebaseAuth _firebaseAuth;

  final TaskSyncQueueRepository _queueRepository;
  final RemoteTaskRepository _remoteRepository;
  final TaskDeltaPullService _deltaPullService;

  Future<TaskSyncResult>? _activeSync;

  bool _stopped = false;
  bool _tokenRefreshed = false;

  int _consecutiveFailures = 0;

  final Stopwatch _retryClock = Stopwatch()..start();

  Duration _retryAllowedAt = Duration.zero;

  bool get isSyncing => _activeSync != null;

  bool get isStopped => _stopped;

  // The UI reads this monotonic deadline; reading it never touches Firebase.
  Duration get remainingRetryDelay {
    final remaining = _retryAllowedAt - _retryClock.elapsed;
    return remaining > Duration.zero ? remaining : Duration.zero;
  }

  // =========================================
  // SESSION VALIDATION
  // =========================================

  bool get _canSync {
    final user = _firebaseAuth.currentUser;

    return !_stopped &&
        user != null &&
        user.uid == _userId &&
        user.emailVerified;
  }

  // =========================================
  // START SYNCHRONIZATION
  // =========================================

  Future<TaskSyncResult> sync({bool forcePull = true}) {
    if (_stopped) {
      return Future<TaskSyncResult>.error(
        StateError('Synchronization engine is stopped.'),
      );
    }

    // Concurrent callers share the same sync operation.
    return _activeSync ??= _runSync(forcePull).whenComplete(() {
      _activeSync = null;
    });
  }

  // =========================================
  // MAIN SYNCHRONIZATION CYCLE
  // =========================================

  Future<TaskSyncResult> _runSync(bool forcePull) async {
    int uploadedCount = 0;
    CloudApplyResult? downloadResult;
    bool downloadSkipped = false;

    Future<TaskSyncResult> finish(
      TaskSyncStatus status, {
      String? errorCode,
      Duration? retryAfter,
    }) async {
      // Read all queue counts from one SQLite snapshot.
      final summary = await _queueRepository.getQueueSummary();

      // Maintain the existing meaning of pendingCount:
      // pending + in-flight operations.
      final pendingCount = summary.pendingCount + summary.inFlightCount;

      final conflictCount = summary.conflictCount;

      // The session may have stopped while reading SQLite.
      final effectiveStatus = _canSync ? status : TaskSyncStatus.stopped;

      final finalStatus =
          effectiveStatus == TaskSyncStatus.completed &&
              summary.hasPendingChanges
          ? TaskSyncStatus.incomplete
          : effectiveStatus;

      // Only continue automatically after a successful
      // cycle when immediately eligible work remains.
      final hasMoreWork =
          effectiveStatus == TaskSyncStatus.completed &&
          summary.hasEligibleOperations;

      return TaskSyncResult(
        status: finalStatus,
        uploadedCount: uploadedCount,
        pendingCount: pendingCount,
        conflictCount: conflictCount,
        downloadResult: downloadResult,
        errorCode: errorCode,
        retryAfter: retryAfter,
        hasMoreWork: hasMoreWork,
        downloadSkipped: downloadSkipped,
      );
    }

    Future<TaskSyncResult> handleRemoteFailure(Object error) {
      final errorCode = _getErrorCode(error);

      final retryable = _isRetryable(errorCode);

      final retryDelay = _registerFailure(errorCode);

      return finish(
        retryable ? TaskSyncStatus.retryLater : TaskSyncStatus.blocked,
        errorCode: errorCode,
        retryAfter: retryDelay,
      );
    }

    if (!_canSync) {
      return finish(TaskSyncStatus.stopped);
    }

    // Respect retry backoff.
    final remainingDelay = remainingRetryDelay;

    if (remainingDelay > Duration.zero) {
      return finish(TaskSyncStatus.retryLater, retryAfter: remainingDelay);
    }

    // Refresh Firebase token once per engine session.
    // This ensures recent email verification claims
    // can be reflected in Firestore requests.
    if (!_tokenRefreshed) {
      try {
        final user = _firebaseAuth.currentUser!;

        await user.getIdToken(true);

        _tokenRefreshed = true;
      } catch (error) {
        return handleRemoteFailure(error);
      }
    }

    if (!_canSync) {
      return finish(TaskSyncStatus.stopped);
    }

    // Recover any operations interrupted by an
    // earlier application or worker shutdown.
    await _queueRepository.recoverInterruptedOperations();

    // =======================================
    // UPLOAD PENDING MUTATIONS
    // =======================================

    for (int processed = 0; processed < _maxMutationsPerCycle; processed++) {
      if (!_canSync) {
        return finish(TaskSyncStatus.stopped);
      }

      final mutation = await _queueRepository.claimNext();

      if (mutation == null) {
        break;
      }

      // Session may have changed while claiming.
      if (!_canSync) {
        await _queueRepository.markFailed(
          mutation: mutation,
          errorCode: 'session_stopped',
        );

        return finish(TaskSyncStatus.stopped);
      }

      final RemoteMutationResult result;

      try {
        result = await _uploadMutation(mutation);
      } catch (error) {
        final errorCode = _getErrorCode(error);

        await _queueRepository.markFailed(
          mutation: mutation,
          errorCode: errorCode,
        );

        return handleRemoteFailure(error);
      }

      if (result.isConflict) {
        await _queueRepository.markConflict(mutation: mutation);

        // Continue processing other eligible tasks.
        continue;
      }

      if (!result.isSuccessful) {
        throw StateError('Unexpected remote mutation result.');
      }

      // Acknowledge successful writes even if
      // a stop was requested during the cloud call.
      await _queueRepository.acknowledge(mutation: mutation, result: result);

      uploadedCount++;
    }

    if (!_canSync) {
      return finish(TaskSyncStatus.stopped);
    }

    // =======================================
    // DOWNLOAD CLOUD RECORDS
    // =======================================

    try {
      downloadResult = await _deltaPullService.pull(
        force: forcePull || uploadedCount > 0 || _consecutiveFailures > 0,
        isActive: () => _canSync,
      );
      if (!_canSync) {
        return await finish(TaskSyncStatus.stopped);
      }
      downloadSkipped = downloadResult == null;
    } on FirebaseException catch (error) {
      return handleRemoteFailure(error);
    }

    // Reset backoff after a successful cycle.
    _consecutiveFailures = 0;
    _retryAllowedAt = Duration.zero;

    return finish(_canSync ? TaskSyncStatus.completed : TaskSyncStatus.stopped);
  }

  // =========================================
  // UPLOAD INDIVIDUAL MUTATION
  // =========================================

  Future<RemoteMutationResult> _uploadMutation(TaskSyncMutation mutation) {
    return switch (mutation.operation) {
      TaskSyncOperation.upsert => _remoteRepository.upsertTask(
        task: mutation.task!,
        baseRevision: mutation.baseRevision,
        mutationId: mutation.mutationId,
      ),

      TaskSyncOperation.delete => _remoteRepository.deleteTask(
        taskId: mutation.taskId,
        baseRevision: mutation.baseRevision,
        mutationId: mutation.mutationId,
      ),
    };
  }

  // =========================================
  // ERROR CLASSIFICATION
  // =========================================

  String _getErrorCode(Object error) {
    if (error is FirebaseException) {
      return error.code;
    }

    // Do not persist raw exception messages that
    // may contain sensitive information.
    return 'unexpected_remote_error';
  }

  bool _isRetryable(String errorCode) {
    return const {
      'unavailable',
      'deadline-exceeded',
      'aborted',
      'cancelled',
      'internal',
      'unknown',
      'resource-exhausted',
      'network-request-failed',
    }.contains(errorCode);
  }

  // =========================================
  // RETRY BACKOFF
  // =========================================

  Duration _registerFailure(String errorCode) {
    _consecutiveFailures++;

    // Quota exhaustion must not retry every minute indefinitely.
    if (errorCode == 'resource-exhausted') {
      final minutes = switch (_consecutiveFailures) {
        1 => 15,
        2 => 30,
        _ => 60,
      };
      final delay = Duration(minutes: minutes);
      _retryAllowedAt = _retryClock.elapsed + delay;
      return delay;
    }

    final seconds = switch (_consecutiveFailures) {
      1 => 5,
      2 => 10,
      3 => 20,
      4 => 40,
      _ => 60,
    };

    final delay = Duration(seconds: seconds);

    _retryAllowedAt = _retryClock.elapsed + delay;

    return delay;
  }

  // =========================================
  // STOP SYNCHRONIZATION
  // =========================================

  Future<void> stop() async {
    _stopped = true;

    final activeSync = _activeSync;

    if (activeSync == null) return;

    try {
      // Let the current operation finish safely.
      await activeSync;
    } catch (_) {
      // The original sync caller receives the error.
      // An interrupted mutation remains recoverable.
    }
  }
}
