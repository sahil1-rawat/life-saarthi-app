import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../data/repositories/task_sync_queue_repository.dart';
import 'task_notifier.dart';
import 'task_sync_controller.dart';

final taskSyncStatusProvider = FutureProvider.autoDispose<TaskSyncQueueSummary>(
  (ref) {
    // Refresh after local task changes.
    ref.watch(taskNotifierProvider);

    // Refresh when synchronization state changes.
    ref.watch(taskSyncControllerProvider);

    final databaseService = ref.watch(databaseProvider);

    final repository = TaskSyncQueueRepository(
      databaseService: databaseService,
    );

    return repository.getQueueSummary();
  },
);
