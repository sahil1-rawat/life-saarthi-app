import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/providers/database_provider.dart';
import '../../data/repositories/task_bulk_repository.dart';
import 'task_repository_provider.dart';

final taskBulkRepositoryProvider = Provider<TaskBulkRepository>((ref) {
  final repository = TaskBulkRepository(
    databaseService: ref.watch(databaseProvider),
    onLocalMutation: ref.watch(taskLocalChangesProvider).notify,
  );
  ref.onDispose(() => unawaited(repository.close()));
  return repository;
});
