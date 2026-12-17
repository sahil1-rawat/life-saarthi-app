import 'package:flutter/material.dart';
import 'package:life_saarthi_app/core/widgets/layout/responsive_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/time_service.dart';
import '../../../../core/widgets/app_toast.dart';
import '../../data/models/task.dart';
import '../../data/repositories/task_bulk_repository.dart';
import '../../utils/bulk_task_input.dart';
import '../providers/task_notifier.dart';
import 'add_task_bottom_sheet.dart';

Future<void> showTaskCreationMenu(BuildContext context, WidgetRef ref) async {
  FocusScope.of(context).unfocus();
  final bulk = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: false,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.add_task),
              title: const Text('Add single task'),
              onTap: () => Navigator.of(sheetContext).pop(false),
            ),
            ListTile(
              leading: const Icon(Icons.playlist_add),
              title: const Text('Add multiple tasks'),
              onTap: () => Navigator.of(sheetContext).pop(true),
            ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || bulk == null) {
    return;
  }
  if (bulk) {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const BulkAddTasksScreen()));
  } else {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: false,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => AddTaskBottomSheet(
        onTaskAdded: (task) =>
            ref.read(taskNotifierProvider.notifier).addTask(task),
      ),
    );
  }
}

Future<void> openTaskSelection(BuildContext context, {String? initialId}) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BulkTaskSelectionScreen(initialId: initialId),
      ),
    );

Future<bool> _confirmDelete(
  BuildContext context,
  int count, {
  required bool all,
}) async =>
    (await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => ResponsiveAlertDialog(
        title: Text(all ? 'Delete all tasks?' : 'Delete selected tasks?'),
        content: Text(
          'Delete $count ${count == 1 ? 'task' : 'tasks'} from this device? This cannot be undone. Cloud deletion is queued and conflicts may require review.${all ? ' Only tasks currently saved on this device are included. Sync first to include cloud-only tasks.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(all ? 'Delete all' : 'Delete'),
          ),
        ],
      ),
    )) ??
    false;

void _reportResult(BuildContext context, TaskBulkResult result, String title) {
  if (result.refreshWarning) {
    AppToast.warning(
      context,
      '${result.changedCount} tasks changed locally. Refresh the task list; cloud sync is separate.',
      title: 'Saved — refresh needed',
    );
  } else if (result.changedCount == 0) {
    AppToast.info(context, 'No changes were needed.', title: 'Tasks unchanged');
  } else {
    AppToast.success(
      context,
      '${result.changedCount} ${result.changedCount == 1 ? 'task' : 'tasks'} changed locally.',
      title: title,
    );
  }
}

Future<DateTime?> _pickDate(BuildContext context) {
  final today = TimeService.instance.today;
  return showDatePicker(
    context: context,
    useRootNavigator: false,
    initialDate: today,
    firstDate: today,
    lastDate: DateTime(today.year + 10, today.month, today.day),
  );
}

class BulkAddTasksScreen extends ConsumerStatefulWidget {
  const BulkAddTasksScreen({super.key});
  @override
  ConsumerState<BulkAddTasksScreen> createState() => _BulkAddTasksScreenState();
}

class _BulkAddTasksScreenState extends ConsumerState<BulkAddTasksScreen> {
  String _input = '';
  TaskPriority _priority = TaskPriority.medium;
  DateTime? _dueDate;
  bool _busy = false;

  Future<void> _save() async {
    if (_busy) {
      return;
    }
    final titles = BulkTaskInput.parse(_input);
    if (BulkTaskInput.validate(titles) != null) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final tasks = BulkTaskInput.createTasks(
        titles: titles,
        priority: _priority,
        dueDate: _dueDate,
        createdAt: TimeService.instance.nowUtc,
      );
      final result = await ref
          .read(taskNotifierProvider.notifier)
          .runBulk((repository) => repository.addTasks(tasks));
      if (!mounted) {
        return;
      }
      _reportResult(context, result, 'Tasks added');
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Unable to add tasks. Please try again.',
          title: 'Task creation failed',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final taskState = ref.watch(taskNotifierProvider);
    final titles = BulkTaskInput.parse(_input);
    final error = BulkTaskInput.validate(titles);
    final today = TimeService.instance.today;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Add multiple tasks')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Enter one task per line. Blank lines are ignored. Duplicate titles are allowed.',
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('bulk-task-input'),
                enabled: !_busy,
                minLines: 5,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                onChanged: (value) => setState(() => _input = value),
                decoration: const InputDecoration(
                  labelText: 'Task titles',
                  hintText: 'Pay bill\nBuy groceries',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${titles.length} tasks detected (max ${BulkTaskInput.maxTasks})',
              ),
              if (error != null && _input.isNotEmpty)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 16),
              const Text('Default priority'),
              SegmentedButton<TaskPriority>(
                segments: const [
                  ButtonSegment(value: TaskPriority.low, label: Text('Low')),
                  ButtonSegment(
                    value: TaskPriority.medium,
                    label: Text('Medium'),
                  ),
                  ButtonSegment(value: TaskPriority.high, label: Text('High')),
                ],
                selected: {_priority},
                onSelectionChanged: _busy
                    ? null
                    : (value) => setState(() => _priority = value.single),
              ),
              const SizedBox(height: 16),
              const Text('Default due date'),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    label: const Text('No due date'),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _dueDate = null),
                  ),
                  ActionChip(
                    label: const Text('Today'),
                    onPressed: _busy
                        ? null
                        : () => setState(() => _dueDate = today),
                  ),
                  ActionChip(
                    label: const Text('Tomorrow'),
                    onPressed: _busy
                        ? null
                        : () => setState(
                            () => _dueDate = DateTime(
                              today.year,
                              today.month,
                              today.day + 1,
                            ),
                          ),
                  ),
                  ActionChip(
                    label: const Text('Custom date'),
                    onPressed: _busy
                        ? null
                        : () async {
                            final date = await _pickDate(context);
                            if (mounted && date != null) {
                              setState(() => _dueDate = date);
                            }
                          },
                  ),
                ],
              ),
              Text(
                _dueDate == null
                    ? 'No due date selected'
                    : MaterialLocalizations.of(
                        context,
                      ).formatMediumDate(_dueDate!),
              ),
              const SizedBox(height: 16),
              if (titles.isNotEmpty) ...[
                const Text('Preview'),
                for (final title in titles.take(10))
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.radio_button_unchecked),
                    title: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (titles.length > 10) Text('And ${titles.length - 10} more…'),
              ],
              if (!taskState.hasValue)
                Text(
                  taskState.hasError
                      ? 'Unable to load tasks. Return and try again.'
                      : 'Loading your tasks…',
                ),
              FilledButton(
                onPressed: _busy || error != null || !taskState.hasValue
                    ? null
                    : _save,
                child: Text(_busy ? 'Saving…' : 'Add ${titles.length} tasks'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _SelectionAction {
  complete,
  pending,
  low,
  medium,
  high,
  date,
  clearDate,
  delete,
}

class BulkTaskSelectionScreen extends ConsumerStatefulWidget {
  const BulkTaskSelectionScreen({super.key, this.initialId});
  final String? initialId;
  @override
  ConsumerState<BulkTaskSelectionScreen> createState() =>
      _BulkTaskSelectionScreenState();
}

class _BulkTaskSelectionScreenState
    extends ConsumerState<BulkTaskSelectionScreen> {
  late final Set<String> _selected = {
    if (widget.initialId != null) widget.initialId!,
  };
  String _query = '';
  bool _busy = false;

  Future<void> _apply(_SelectionAction action, Set<String> ids) async {
    if (_busy || ids.isEmpty) {
      return;
    }
    setState(() => _busy = true);
    try {
      DateTime? date;
      if (action == _SelectionAction.date) {
        date = await _pickDate(context);
        if (!mounted || date == null) {
          return;
        }
      }
      if (action == _SelectionAction.delete) {
        final confirmed = await _confirmDelete(context, ids.length, all: false);
        if (!mounted || !confirmed) {
          return;
        }
      }
      final result = await ref
          .read(taskNotifierProvider.notifier)
          .runBulk(
            (repository) => switch (action) {
              _SelectionAction.complete => repository.changeStatus(
                ids,
                TaskStatus.completed,
                TimeService.instance.nowUtc,
              ),
              _SelectionAction.pending => repository.changeStatus(
                ids,
                TaskStatus.pending,
                TimeService.instance.nowUtc,
              ),
              _SelectionAction.low => repository.changePriority(
                ids,
                TaskPriority.low,
              ),
              _SelectionAction.medium => repository.changePriority(
                ids,
                TaskPriority.medium,
              ),
              _SelectionAction.high => repository.changePriority(
                ids,
                TaskPriority.high,
              ),
              _SelectionAction.date => repository.changeDueDate(ids, date),
              _SelectionAction.clearDate => repository.changeDueDate(ids, null),
              _SelectionAction.delete => repository.deleteSelected(ids),
            },
          );
      if (!mounted) {
        return;
      }
      setState(_selected.clear);
      _reportResult(
        context,
        result,
        action == _SelectionAction.delete ? 'Tasks deleted' : 'Tasks updated',
      );
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Unable to apply changes. Review the current task list and try again.',
          title: 'Bulk task operation failed',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(taskNotifierProvider);
    final tasks = state.asData?.value ?? const <Task>[];
    final visible = tasks
        .where(
          (task) => '${task.title} ${task.description ?? ''}'
              .toLowerCase()
              .contains(_query.trim().toLowerCase()),
        )
        .toList();
    final ids = visible.map((task) => task.id).toSet();
    final selected = _selected.intersection(ids);
    final allSelected = ids.isNotEmpty && selected.length == ids.length;
    final selectionLabel = allSelected ? 'Deselect all' : 'Select all shown';
    final toggleSelection = _busy || ids.isEmpty
        ? null
        : () => setState(() {
            _selected.clear();
            if (!allSelected) _selected.addAll(ids);
          });
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${selected.length} selected'),
          actions: [
            if (largeText)
              IconButton(
                onPressed: toggleSelection,
                tooltip: selectionLabel,
                icon: Icon(allSelected ? Icons.deselect : Icons.select_all),
              )
            else
              TextButton(
                onPressed: toggleSelection,
                child: Text(selectionLabel),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final footer = _buildSelectionActions(selected);
              final scrollFooter =
                  constraints.maxHeight < (largeText ? 320 : 240);
              final content = CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: TextField(
                        enabled: !_busy,
                        decoration: const InputDecoration(
                          labelText: 'Search tasks',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (value) => setState(() {
                          _query = value;
                          _selected.clear();
                        }),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 4,
                      child: _busy ? const LinearProgressIndicator() : null,
                    ),
                  ),
                  if (state.isLoading)
                    const SliverToBoxAdapter(
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (state.hasError)
                    SliverToBoxAdapter(
                      child: Center(
                        child: TextButton(
                          onPressed: _busy
                              ? null
                              : () => ref.invalidate(taskNotifierProvider),
                          child: const Text('Retry loading tasks'),
                        ),
                      ),
                    )
                  else if (visible.isEmpty)
                    const SliverToBoxAdapter(
                      child: Center(child: Text('No matching tasks')),
                    )
                  else
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final task = visible[index];
                        return CheckboxListTile(
                          key: ValueKey(task.id),
                          value: selected.contains(task.id),
                          onChanged: _busy
                              ? null
                              : (checked) => setState(() {
                                  if (checked == true) {
                                    _selected.add(task.id);
                                  } else {
                                    _selected.remove(task.id);
                                  }
                                }),
                          title: Text(task.title),
                          subtitle: Text(
                            '${task.status.name} · ${task.priority.name}',
                          ),
                        );
                      },
                    ),
                  if (scrollFooter) SliverToBoxAdapter(child: footer),
                ],
              );
              if (scrollFooter) return content;
              return Column(
                children: [
                  Expanded(child: content),
                  footer,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionActions(Set<String> selected) => Padding(
    padding: const EdgeInsets.all(12),
    child: OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        PopupMenuButton<_SelectionAction>(
          enabled: !_busy && selected.isNotEmpty,
          onSelected: (action) => _apply(action, selected),
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: _SelectionAction.complete,
              child: Text('Mark completed'),
            ),
            PopupMenuItem(
              value: _SelectionAction.pending,
              child: Text('Mark pending'),
            ),
            PopupMenuItem(
              value: _SelectionAction.low,
              child: Text('Low priority'),
            ),
            PopupMenuItem(
              value: _SelectionAction.medium,
              child: Text('Medium priority'),
            ),
            PopupMenuItem(
              value: _SelectionAction.high,
              child: Text('High priority'),
            ),
            PopupMenuItem(
              value: _SelectionAction.date,
              child: Text('Change due date'),
            ),
            PopupMenuItem(
              value: _SelectionAction.clearDate,
              child: Text('Clear due date'),
            ),
          ],
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Text('Update selected'),
          ),
        ),
        FilledButton.icon(
          onPressed: _busy || selected.isEmpty
              ? null
              : () => _apply(_SelectionAction.delete, selected),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete'),
        ),
      ],
    ),
  );
}

class DeleteAllTasksTile extends ConsumerStatefulWidget {
  const DeleteAllTasksTile({super.key});
  @override
  ConsumerState<DeleteAllTasksTile> createState() => _DeleteAllTasksTileState();
}

class _DeleteAllTasksTileState extends ConsumerState<DeleteAllTasksTile> {
  bool _busy = false;
  Future<void> _delete(Set<String> ids) async {
    if (_busy || ids.isEmpty) {
      return;
    }
    setState(() => _busy = true);
    try {
      final confirmed = await _confirmDelete(context, ids.length, all: true);
      if (!mounted || !confirmed) {
        return;
      }
      final result = await ref
          .read(taskNotifierProvider.notifier)
          .runBulk((repository) => repository.deleteAll(ids));
      if (mounted) {
        _reportResult(context, result, 'All reviewed tasks deleted');
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(
          context,
          'Unable to delete tasks. Refresh the list and review again.',
          title: 'Task deletion failed',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(taskNotifierProvider);
    final ids = (state.asData?.value ?? const <Task>[])
        .map((task) => task.id)
        .toSet();
    return ListTile(
      leading: Icon(
        Icons.delete_forever_outlined,
        color: Theme.of(context).colorScheme.error,
      ),
      title: const Text('Delete all tasks'),
      subtitle: Text(
        _busy
            ? 'Working…'
            : state.isLoading
            ? 'Loading tasks…'
            : state.hasError
            ? 'Unable to load tasks'
            : '${ids.length} local tasks · sync first for cloud-only tasks',
      ),
      enabled: !_busy && ids.isNotEmpty && !state.isLoading,
      onTap: () => _delete(ids),
    );
  }
}
