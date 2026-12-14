import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/repositories/task_repository.dart';

// =========================================
// LOCAL TASK CHANGE NOTIFICATIONS
// =========================================

class TaskLocalChanges {
  final StreamController<void> _controller = StreamController<void>.broadcast();

  Stream<void> get stream => _controller.stream;

  bool get isClosed => _controller.isClosed;

  void notify() {
    if (_controller.isClosed) {
      return;
    }

    _controller.add(null);
  }

  void dispose() {
    if (_controller.isClosed) {
      return;
    }

    unawaited(_controller.close());
  }
}

// =========================================
// SESSION-SPECIFIC CHANGE PROVIDER
// =========================================

final taskLocalChangesProvider = Provider<TaskLocalChanges>((ref) {
  final changes = TaskLocalChanges();

  ref.onDispose(changes.dispose);

  return changes;
});

// =========================================
// TASK REPOSITORY PROVIDER
// =========================================

final taskRepositoryProvider = Provider<TaskRepository>((ref) {
  final databaseService = ref.watch(databaseProvider);

  final localChanges = ref.watch(taskLocalChangesProvider);

  // Shutdown boundary: reject new operations once the session begins
  // closing; DatabaseService drains operations accepted before that (QA-C01.02).
  final lifecycle = ref.watch(userSessionLifecycleProvider);

  return TaskRepository(
    databaseService: databaseService,
    onLocalMutation: localChanges.notify,
    isSessionClosing: () => lifecycle.isClosing,
  );
});
