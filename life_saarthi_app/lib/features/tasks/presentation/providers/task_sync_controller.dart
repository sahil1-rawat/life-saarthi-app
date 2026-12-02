import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  @override
  TaskSyncResult? build() => null;

  // =========================================
  // MANUAL SYNCHRONIZATION
  // =========================================

  Future<void> syncNow() async {
    if (state.isLoading) {
      return;
    }

    state = const AsyncLoading();

    try {
      final session = ref.read(taskSyncSessionProvider);

      final result = await session.syncNow(
        refreshLocalTasks: () async {
          if (!ref.mounted || session.engine.isStopped) {
            return;
          }

          // Reload SQLite data without recreating
          // the existing TaskNotifier.
          await ref.read(taskNotifierProvider.notifier).refreshTasks();
        },
      );

      if (!ref.mounted) return;

      state = AsyncData(result);
    } catch (error, stackTrace) {
      if (!ref.mounted) return;

      state = AsyncError(error, stackTrace);
    }
  }
}
