import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_lifecycle.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_scheduler.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_sync_session.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_controller.dart';

class UserSession {
  UserSession._({
    required this.userId,
    required this.databaseService,
    required this.container,
    required this.taskSyncSession,
    required this.autoSyncScheduler,
    required this.autoSyncLifecycle,
  });

  final String userId;

  final DatabaseService databaseService;

  final ProviderContainer container;

  final TaskSyncSession taskSyncSession;

  final TaskAutoSyncScheduler autoSyncScheduler;

  final TaskAutoSyncLifecycle autoSyncLifecycle;

  Future<void>? _closeFuture;

  bool _isClosed = false;

  bool get isClosed => _isClosed;

  // =========================================
  // INITIALIZE AUTHENTICATED USER SESSION
  // =========================================

  static Future<UserSession> initialize({required String userId}) async {
    final databaseService = DatabaseService.forUser(userId);

    TaskSyncSession? syncSession;

    ProviderContainer? container;

    TaskAutoSyncScheduler? scheduler;

    TaskAutoSyncLifecycle? lifecycle;

    // Cleanup resources if initialization fails.
    Future<void> disposeResources() async {
      try {
        await scheduler?.waitForIdle();
      } finally {
        try {
          container?.dispose();
        } finally {
          await databaseService.close();
        }
      }
    }

    try {
      // 1. Initialize the user's SQLite database.
      await databaseService.database;

      // 2. Open the user's synchronization session.
      final createdSyncSession = await TaskSyncSession.open(
        userId: userId,
        databaseService: databaseService,
      );

      syncSession = createdSyncSession;

      // 3. Create an independent ProviderContainer.
      final createdContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(databaseService),

          taskSyncSessionProvider.overrideWithValue(createdSyncSession),
        ],
      );

      container = createdContainer;

      // 4. Initialize the session-specific scheduler.
      final createdScheduler = createdContainer.read(
        taskAutoSyncSchedulerProvider,
      );

      scheduler = createdScheduler;

      // 5. Access the local mutation event channel.
      final localChanges = createdContainer.read(taskLocalChangesProvider);

      // 6. Create the lifecycle bridge.
      final createdLifecycle = TaskAutoSyncLifecycle(
        scheduler: createdScheduler,
        localChanges: localChanges.stream,
      );

      lifecycle = createdLifecycle;

      // Automatic synchronization will be activated
      // separately after session initialization.

      return UserSession._(
        userId: userId,
        databaseService: databaseService,
        container: createdContainer,
        taskSyncSession: createdSyncSession,
        autoSyncScheduler: createdScheduler,
        autoSyncLifecycle: createdLifecycle,
      );
    } catch (_) {
      // Prevent new synchronization requests.
      scheduler?.dispose();

      try {
        await lifecycle?.close();
      } finally {
        final activeSession = syncSession;

        if (activeSession != null) {
          await activeSession.close(afterStop: disposeResources);
        } else {
          await disposeResources();
        }
      }

      rethrow;
    }
  }

  // =========================================
  // ACTIVATE AUTOMATIC SYNCHRONIZATION
  // =========================================

  void startAutomaticSync() {
    if (_isClosed) {
      return;
    }

    autoSyncLifecycle.start();
  }

  // =========================================
  // CLOSE USER SESSION
  // =========================================

  Future<void> close() {
    _isClosed = true;

    return _closeFuture ??= _close();
  }

  Future<void> _close() async {
    try {
      // 1. Dispose scheduler.
      // 2. Remove lifecycle observer.
      // 3. Cancel local mutation subscription.
      await autoSyncLifecycle.close();
    } finally {
      // 4. Stop the synchronization engine.
      await taskSyncSession.close(
        afterStop: () async {
          try {
            // 5. Wait for the scheduler's active operation.
            await autoSyncScheduler.waitForIdle();
          } finally {
            try {
              // 6. Dispose the user's providers.
              container.dispose();
            } finally {
              // 7. Close the user's SQLite database.
              await databaseService.close();
            }
          }
        },
      );
    }
  }
}
