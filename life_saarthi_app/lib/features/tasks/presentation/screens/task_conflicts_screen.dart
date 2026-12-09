import 'dart:async';
import 'package:flutter/material.dart';
import 'package:life_saarthi_app/core/widgets/layout/responsive_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/task.dart';
import '../../data/models/task_conflict_comparison.dart';
import '../../data/models/task_sync_conflict.dart';
import '../providers/task_conflict_controller.dart';

class TaskConflictsScreen extends ConsumerStatefulWidget {
  const TaskConflictsScreen({super.key});
  @override
  ConsumerState<TaskConflictsScreen> createState() =>
      _TaskConflictsScreenState();
}

class _TaskConflictsScreenState extends ConsumerState<TaskConflictsScreen> {
  late final TaskConflictController _controller;
  List<TaskSyncConflict> _conflicts = const [];
  TaskConflictComparison? _comparison;
  bool _busy = false;
  bool _confirming = false;
  String? _error;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(taskConflictControllerProvider);
    unawaited(_load());
  }

  Future<void> _load({bool clearNotice = true}) async {
    if (!mounted || _busy) return;
    setState(() {
      _busy = true;
      _comparison = null;
      _error = null;
      if (clearNotice) _notice = null;
    });
    try {
      final list = await _controller.getConflicts();
      if (mounted) setState(() => _conflicts = list);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Unable to read conflicts. Refresh and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(TaskSyncConflict conflict) async {
    if (_busy || _confirming) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final comparison = await _controller.fetchComparison(conflict);
      if (mounted) setState(() => _comparison = comparison);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Unable to load a current comparison. Check your connection or refresh the conflict list. Local changes are preserved.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _label(TaskConflictResolution choice) => switch (choice) {
    TaskConflictResolution.keepLocal => 'Keep my changes',
    TaskConflictResolution.useCloud => 'Use cloud version',
    TaskConflictResolution.keepBoth => 'Keep both versions',
    TaskConflictResolution.saveLocalAsNew => 'Save local as new task',
    TaskConflictResolution.confirmDeletion => 'Confirm deletion',
  };

  String _description(
    TaskConflictResolution choice,
    TaskConflictComparison comparison,
  ) => switch (choice) {
    TaskConflictResolution.keepLocal =>
      'Queue your latest local version against the reviewed cloud revision. A new conflict may occur if another device changes it again.',
    TaskConflictResolution.useCloud =>
      comparison.isCloudDeleted
          ? 'Accept the cloud deletion and discard all unresolved local changes for this task.'
          : 'Replace the local task with the reviewed cloud version and discard all unresolved local changes for this task.',
    TaskConflictResolution.keepBoth =>
      'Keep the cloud task and create a new task containing your latest local version. The new task will be queued for upload.',
    TaskConflictResolution.saveLocalAsNew =>
      'Keep the original cloud task deleted and save your local version with a new task ID.',
    TaskConflictResolution.confirmDeletion =>
      'Queue deletion of the cloud task against its reviewed revision.',
  };

  Future<void> _resolve(TaskConflictResolution choice) async {
    final comparison = _comparison;
    if (_busy ||
        _confirming ||
        comparison == null ||
        !comparison.allowsResolution(choice)) {
      return;
    }
    setState(() => _confirming = true);
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => ResponsiveAlertDialog(
          title: Text(_label(choice)),
          content: Text(_description(choice, comparison)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
    if (!mounted || confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    bool resolved = false;
    try {
      final result = await _controller.resolve(comparison, choice);
      resolved = true;
      if (!mounted) return;
      setState(() {
        _comparison = null;
        _notice = result is TaskConflictResolutionResultWithRefreshWarning
            ? 'Resolution saved. The local screen refresh failed; reopen the task screen to refresh.'
            : result.queuedOperations > 0
            ? 'Resolution saved locally. Changes are queued for synchronization.'
            : 'Cloud version accepted locally.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _comparison = null;
          _error =
              'Resolution not completed. Refresh and review the latest versions before retrying.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && resolved) await _load(clearNotice: false);
  }

  String _date(DateTime? date) =>
      date == null ? 'None' : date.toLocal().toString();

  Widget _version(String heading, Task? task, String emptyText) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(heading, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (task == null)
              Text(emptyText)
            else ...[
              Text(task.title, style: Theme.of(context).textTheme.titleLarge),
              Text('Description: ${task.description ?? "None"}'),
              Text('Priority: ${task.priority.name}'),
              Text('Status: ${task.status.name}'),
              Text('Created: ${_date(task.createdAt)}'),
              Text('Due: ${_date(task.dueDate)}'),
              Text('Completed: ${_date(task.completedAt)}'),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _comparisonWidgets(TaskConflictComparison comparison) => [
    TextButton.icon(
      onPressed: _busy || _confirming ? null : () => _load(),
      icon: const Icon(Icons.arrow_back),
      label: const Text('Back to conflicts'),
    ),
    Text('Local base revision: ${comparison.baseRevision}'),
    Text('Cloud revision: ${comparison.cloudRevision ?? "Missing"}'),
    Text(
      'Unresolved operations: ${comparison.localSnapshot.unresolvedOperationCount}',
    ),
    _version('Your local version', comparison.localTask, 'Deleted locally.'),
    _version(
      'Cloud version',
      comparison.cloudTask,
      comparison.isCloudMissing
          ? 'Cloud document is missing.'
          : 'Deleted in the cloud.',
    ),
    if (!comparison.canResolve)
      const Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'Resolution unavailable for this cloud state. Local changes are preserved. Refresh or investigate before proceeding.',
        ),
      ),
    for (final choice in comparison.availableResolutions)
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton(
          onPressed: _busy || _confirming ? null : () => _resolve(choice),
          child: Text(_label(choice)),
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final comparison = _comparison;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sync conflicts'),
        actions: [
          IconButton(
            tooltip: 'Refresh conflicts',
            onPressed: _busy || _confirming ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(_notice!),
              ),
            if (comparison != null)
              ..._comparisonWidgets(comparison)
            else ...[
              const Text(
                'Review conflicting local and cloud changes. Internet is required to resolve a conflict.',
              ),
              const SizedBox(height: 12),
              if (_conflicts.isEmpty && !_busy && _error == null)
                const Text('No unresolved conflicts.'),
              for (final conflict in _conflicts)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.warning_amber_rounded),
                    title: Text(conflict.displayTitle),
                    subtitle: Text(
                      'Base revision: ${conflict.baseRevision} · ${conflict.unresolvedOperationCount} unresolved',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy || _confirming || _error != null
                        ? null
                        : () => _open(conflict),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
