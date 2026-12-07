import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/services/task_auto_sync_scheduler.dart';
import '../../data/services/task_sync_engine.dart';
import '../../data/services/task_sync_session.dart';
import 'task_notifier.dart';

// Overridden inside the authenticated user session.
final taskSyncSessionProvider = Provider<TaskSyncSession>((ref) {
  throw StateError('Task synchronization session is not initialized.');
});

final taskSyncControllerProvider =
    AsyncNotifierProvider<TaskSyncController, TaskSyncResult?>(
      TaskSyncController.new,
    );

class TaskSyncController extends AsyncNotifier<TaskSyncResult?> {
  Future<TaskAutoSyncOutcome>? _activeSync;

  bool get isSyncing => _activeSync != null;

  @override
  TaskSyncResult? build() => null;

  // =========================================
  // SHARED MANUAL AND AUTOMATIC SYNC
  // =========================================

  Future<TaskAutoSyncOutcome> syncNow({bool forcePull = true}) {
    if (!ref.mounted) {
      return Future.value(const TaskAutoSyncOutcome.blocked());
    }

    // Manual and automatic callers share
    // the same active synchronization.
    return _activeSync ??=
        Future<TaskAutoSyncOutcome>.microtask(
          () => _runSync(forcePull),
        ).whenComplete(() {
          _activeSync = null;
        });
  }

  // =========================================
  // EXECUTE SYNCHRONIZATION
  // =========================================

  Future<TaskAutoSyncOutcome> _runSync(bool forcePull) async {
    if (!ref.mounted) {
      return const TaskAutoSyncOutcome.blocked();
    }

    state = const AsyncLoading();

    try {
      final session = ref.read(taskSyncSessionProvider);

      if (session.engine.isStopped) {
        throw StateError('Synchronization session is closed.');
      }

      final result = await session.syncNow(
        forcePull: forcePull,
        refreshLocalTasks: () async {
          if (!ref.mounted || session.engine.isStopped) {
            return;
          }

          // Refresh the existing TaskNotifier
          // after synchronization.
          await ref.read(taskNotifierProvider.notifier).refreshTasks();
        },
      );

      if (!ref.mounted) {
        return const TaskAutoSyncOutcome.blocked();
      }

      state = AsyncData(result);

      return _mapOutcome(result);
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }

      // Unexpected failures require attention.
      // Do not start an infinite automatic retry.
      return const TaskAutoSyncOutcome.blocked();
    }
  }

  // =========================================
  // MAP ENGINE RESULT TO SCHEDULER OUTCOME
  // =========================================

  TaskAutoSyncOutcome _mapOutcome(TaskSyncResult result) {
    switch (result.status) {
      case TaskSyncStatus.completed:
      case TaskSyncStatus.incomplete:
        if (result.hasMoreWork) {
          return const TaskAutoSyncOutcome.moreWork();
        }

        return const TaskAutoSyncOutcome.idle();

      case TaskSyncStatus.retryLater:
        return TaskAutoSyncOutcome.retry(
          result.retryAfter ?? const Duration(seconds: 5),
        );

      case TaskSyncStatus.blocked:
      case TaskSyncStatus.stopped:
        return const TaskAutoSyncOutcome.blocked();
    }
  }
}

// =========================================
// SESSION-SPECIFIC AUTO SYNC SCHEDULER
// =========================================

final taskAutoSyncSchedulerProvider = Provider<TaskAutoSyncScheduler>((ref) {
  final scheduler = TaskAutoSyncScheduler(
    runSync: () {
      return ref
          .read(taskSyncControllerProvider.notifier)
          .syncNow(forcePull: false);
    },
    runManualSync: () {
      return ref.read(taskSyncControllerProvider.notifier).syncNow();
    },
  );

  ref.onDispose(scheduler.dispose);

  return scheduler;
});
