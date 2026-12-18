import 'package:flutter/material.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';

import '../../../../core/services/time_service.dart';
import '../../../../core/widgets/layout/keyboard_inset_scroll_view.dart';
import '../../data/models/task.dart';
import 'task_priority_options.dart';

class EditTaskBottomSheet extends StatefulWidget {
  const EditTaskBottomSheet({
    super.key,
    required this.task,
    required this.onTaskUpdated,
  });

  final Task task;
  final Future<void> Function(Task task) onTaskUpdated;

  @override
  State<EditTaskBottomSheet> createState() => _EditTaskBottomSheetState();
}

class _EditTaskBottomSheetState extends State<EditTaskBottomSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;

  late TaskPriority _selectedPriority;
  DateTime? _selectedDueDate;

  bool _isSaving = false;

  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();

    _titleController = TextEditingController(text: widget.task.title);

    _descriptionController = TextEditingController(
      text: widget.task.description ?? '',
    );

    _selectedPriority = widget.task.priority;
    _selectedDueDate = widget.task.dueDate?.toLocal();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();

    super.dispose();
  }

  Future<void> _selectDueDate() async {
    final today = TimeService.instance.today;

    final lastDate = today.add(const Duration(days: 3650));

    final dueDate = _selectedDueDate;

    final selectedDay = dueDate == null
        ? today
        : DateTime(dueDate.year, dueDate.month, dueDate.day);

    final initialDate = selectedDay.isBefore(today)
        ? today
        : selectedDay.isAfter(lastDate)
        ? lastDate
        : selectedDay;

    final selectedDate = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: initialDate,
      firstDate: today,
      lastDate: lastDate,
    );

    if (selectedDate == null || !mounted) {
      return;
    }

    setState(() {
      _selectedDueDate = selectedDate;
    });
  }

  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final title = _titleController.text.trim();
    final description = _descriptionController.text.trim();

    final updatedTask = widget.task.copyWith(
      title: title,
      description: description.isEmpty ? null : description,
      clearDescription: description.isEmpty,
      priority: _selectedPriority,
      clearDueDate: _selectedDueDate == null,
      dueDate: _selectedDueDate,
    );

    try {
      await widget.onTaskUpdated(updatedTask);

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isSaving = false;
      });

      AppToast.error(
        context,
        'Unable to update task. Please try again.',
        title: 'Task Update Failed',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        FocusManager.instance.primaryFocus?.unfocus();
      },
      behavior: HitTestBehavior.translucent,
      child: KeyboardInsetScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),

              const SizedBox(height: 20),

              Text(
                'Edit Task',
                style: Theme.of(context).textTheme.headlineSmall,
              ),

              const SizedBox(height: 20),

              TextFormField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Task title',
                  prefixIcon: Icon(Icons.task_alt),
                ),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter a task title';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              TextFormField(
                controller: _descriptionController,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  prefixIcon: Icon(Icons.notes_outlined),
                  alignLabelWithHint: true,
                ),
              ),

              const SizedBox(height: 20),

              Text('Priority', style: Theme.of(context).textTheme.titleMedium),

              const SizedBox(height: 8),

              TaskPriorityOptions(
                selected: _selectedPriority,
                onSelected: (priority) {
                  setState(() => _selectedPriority = priority);
                },
              ),

              const SizedBox(height: 20),

              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: const Text('Due date'),
                subtitle: Text(
                  _selectedDueDate == null
                      ? 'No due date'
                      : _formatDate(_selectedDueDate!),
                ),
                trailing: _selectedDueDate == null
                    ? const Icon(Icons.chevron_right)
                    : IconButton(
                        onPressed: () {
                          setState(() {
                            _selectedDueDate = null;
                          });
                        },
                        icon: const Icon(Icons.clear),
                      ),
                onTap: _selectDueDate,
              ),

              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _isSaving ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save Changes'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatDate(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');

    final month = date.month.toString().padLeft(2, '0');

    return '$day/$month/${date.year}';
  }
}
