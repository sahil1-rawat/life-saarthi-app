import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/tasks/data/repositories/task_bulk_repository.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_bulk_repository_provider.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_lifecycle.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_scheduler.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_sync_session.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_conflict_controller.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_sync_controller.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/profile_providers.dart';

import '../../features/finance/presentation/providers/review_inbox_controller.dart';
import '../../features/finance/presentation/providers/review_pilot.dart';
import 'user_session_lifecycle.dart';

class UserSession {
  UserSession._({
    required this.userId,
    required this.databaseService,
    required this.container,
    required this.taskSyncSession,
    required this.autoSyncScheduler,
    required this.autoSyncLifecycle,
    required this.conflictController,
    required this.bulkRepository,
    required UserSessionLifecycle lifecycle,
  }) : _lifecycle = lifecycle;
  final String userId;
  final DatabaseService databaseService;
  final ProviderContainer container;
  final TaskSyncSession taskSyncSession;
  final TaskAutoSyncScheduler autoSyncScheduler;
  final TaskAutoSyncLifecycle autoSyncLifecycle;
  final TaskConflictController conflictController;
  final TaskBulkRepository bulkRepository;
  final UserSessionLifecycle _lifecycle;
  Future<void>? _closeFuture;
  bool get isClosed => _lifecycle.isClosing;

  static Future<UserSession> initialize({required String userId}) async {
    final databaseService = DatabaseService.forUser(userId);
    // Created before the sync session so the Tasks sync repositories can be
    // gated by the same lifecycle instance the session closes (QA-C09 Phase 1).
    final sessionLifecycle = UserSessionLifecycle();
    TaskSyncSession? syncSession;
    ProviderContainer? container;
    TaskAutoSyncScheduler? scheduler;
    TaskAutoSyncLifecycle? lifecycle;
    TaskConflictController? conflictController;
    TaskBulkRepository? bulkRepository;

    Future<void> disposeResources() async {
      try {
        await bulkRepository?.close();
        await conflictController?.close();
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
      await databaseService.database;
      final createdSyncSession = await TaskSyncSession.open(
        userId: userId,
        databaseService: databaseService,
        isSessionClosing: () => sessionLifecycle.isClosing,
      );
      syncSession = createdSyncSession;
      final createdContainer = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(databaseService),
          profileSessionUidProvider.overrideWithValue(userId),
          taskSyncSessionProvider.overrideWithValue(createdSyncSession),
          userSessionLifecycleProvider.overrideWithValue(sessionLifecycle),
        ],
      );
      container = createdContainer;
      final createdBulkRepository = createdContainer.read(
        taskBulkRepositoryProvider,
      );
      bulkRepository = createdBulkRepository;
      final createdScheduler = createdContainer.read(
        taskAutoSyncSchedulerProvider,
      );
      scheduler = createdScheduler;
      final changes = createdContainer.read(taskLocalChangesProvider);
      final createdLifecycle = TaskAutoSyncLifecycle(
        scheduler: createdScheduler,
        localChanges: changes.stream,
      );
      lifecycle = createdLifecycle;
      final createdConflictController = createdContainer.read(
        taskConflictControllerProvider,
      );
      conflictController = createdConflictController;
      final session = UserSession._(
        userId: userId,
        databaseService: databaseService,
        container: createdContainer,
        taskSyncSession: createdSyncSession,
        autoSyncScheduler: createdScheduler,
        autoSyncLifecycle: createdLifecycle,
        conflictController: createdConflictController,
        bulkRepository: createdBulkRepository,
        lifecycle: createdContainer.read(userSessionLifecycleProvider),
      );
      session.startAutomaticSync();
      // The coordinator owns the attempt and reports seed failures in state.
      // On close it retires publication while DatabaseService drains SQLite.
      unawaited(
        createdContainer
            .read(financeCategoryInitializationProvider.notifier)
            .retry(),
      );
      // AT-06 sub-step 4: startup retention scheduling for the durable
      // review inbox. The feature gate is disabled by default, so this
      // performs no work in production; when enabled it runs the bounded
      // catch-up behind the at-most-once-daily guard. Failures are handled
      // inside the controller and never block session startup or unrelated
      // Finance functionality.
      unawaited(
        createdContainer
            .read(reviewInboxControllerProvider.notifier)
            .startSession(),
      );
      return session;
    } catch (_) {
      scheduler?.dispose();
      final closingBulk = bulkRepository?.close();
      // Mark conflict work closed immediately, before releasing resources.
      final closingConflicts = conflictController?.close();
      try {
        await lifecycle?.close();
      } finally {
        await closingBulk;
        final activeSession = syncSession;
        if (activeSession != null) {
          await activeSession.close(
            afterStop: () async {
              await closingConflicts;
              await disposeResources();
            },
          );
        } else {
          await closingConflicts;
          await disposeResources();
        }
      }
      rethrow;
    }
  }

  void startAutomaticSync() {
    if (isClosed) return;
    autoSyncLifecycle.start();
  }

  Future<void> close() {
    if (!_lifecycle.isClosing && container.exists(reviewPilotProvider)) {
      container.read(reviewPilotProvider.notifier).clear();
    }
    _lifecycle.beginClose();
    return _closeFuture ??= _close();
  }

  Future<void> _close() async {
    // Reject new conflict requests synchronously before any await.
    final closingConflicts = conflictController.close();
    final closingBulk = bulkRepository.close();
    try {
      await autoSyncLifecycle.close();
    } finally {
      await taskSyncSession.close(
        afterStop: () async {
          try {
            // Existing sync session waits for its own work. Also wait for
            // comparison/resolution work and the shared scheduler Future.
            await closingConflicts;
            await closingBulk;
            await autoSyncScheduler.waitForIdle();
          } finally {
            try {
              container.dispose();
            } finally {
              await databaseService.close();
            }
          }
        },
      );
    }
  }
}
