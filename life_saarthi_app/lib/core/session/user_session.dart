import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_sync_session.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_controller.dart';

import '../providers/database_provider.dart';
import '../services/database_service.dart';

class UserSession {
  UserSession._({
    required this.userId,
    required this.databaseService,
    required this.container,
    required this.taskSyncSession,
  });

  final String userId;

  final DatabaseService databaseService;

  final ProviderContainer container;

  final TaskSyncSession taskSyncSession;

  Future<void>? _closeFuture;

  bool _isClosed = false;

  // True once session shutdown has been requested.
  bool get isClosed => _isClosed;

  // =========================================
  // INITIALIZE USER SESSION
  // =========================================

  static Future<UserSession> initialize({required String userId}) async {
    final databaseService = DatabaseService.forUser(userId);

    TaskSyncSession? taskSyncSession;
    ProviderContainer? container;

    Future<void> disposeResources() async {
      try {
        container?.dispose();
      } finally {
        await databaseService.close();
      }
    }

    try {
      // 1. Initialize the user-specific database.
      await databaseService.database;

      // 2. Acquire synchronization ownership.
      final syncSession = await TaskSyncSession.open(
        userId: userId,
        databaseService: databaseService,
      );

      taskSyncSession = syncSession;

      // 3. Create an isolated Riverpod container.
      final sessionContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(databaseService),

          taskSyncSessionProvider.overrideWithValue(syncSession),
        ],
      );

      container = sessionContainer;

      // 4. Return the initialized user session.
      return UserSession._(
        userId: userId,
        databaseService: databaseService,
        container: sessionContainer,
        taskSyncSession: syncSession,
      );
    } catch (_) {
      // Release all acquired resources if any
      // initialization step fails.
      final syncSession = taskSyncSession;

      if (syncSession != null) {
        await syncSession.close(afterStop: disposeResources);
      } else {
        await disposeResources();
      }

      rethrow;
    }
  }

  // =========================================
  // CLOSE USER SESSION
  // =========================================

  Future<void> close() {
    _isClosed = true;

    return _closeFuture ??= _close();
  }

  Future<void> _close() async {
    await taskSyncSession.close(
      afterStop: () async {
        try {
          container.dispose();
        } finally {
          await databaseService.close();
        }
      },
    );
  }
}
