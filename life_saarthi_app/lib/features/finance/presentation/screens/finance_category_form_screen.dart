import 'package:flutter/material.dart';
import '../widgets/finance_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_category.dart';
import '../../data/models/finance_category_validation_error.dart';
import '../../data/models/finance_category_update_error.dart';
import '../../data/models/finance_enums.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_category_repository_provider.dart';
import '../widgets/finance_category_icon_picker.dart';
import '../widgets/finance_category_icons.dart';
import '../widgets/finance_dashboard_colors.dart';

class FinanceCategoryFormScreen extends ConsumerStatefulWidget {
  const FinanceCategoryFormScreen.add({super.key, required this.initialType})
    : original = null;

  FinanceCategoryFormScreen.edit({super.key, required FinanceCategory category})
    : original = category,
      initialType = category.type;

  final FinanceCategory? original;

  final FinanceCategoryType initialType;

  @override
  ConsumerState<FinanceCategoryFormScreen> createState() =>
      _FinanceCategoryFormScreenState();
}

class _FinanceCategoryFormScreenState
    extends ConsumerState<FinanceCategoryFormScreen> {
  final _form = GlobalKey<FormState>();
  final _nameField = GlobalKey<FormFieldState<String>>();
  late final _name = TextEditingController(text: _original?.name);
  late FinanceCategory? _original = widget.original;
  late FinanceCategoryType _type = widget.initialType;
  late String _iconKey = _original?.iconKey ?? FinanceCategoryIcons.genericKey;
  FinanceCategoryUpdateIssue? _editIssue;
  bool _reloadFailed = false;
  String? _nameConflict;
  bool _saveFailed = false;
  bool _nameDirty = false;
  bool _saving = false;
  bool _pickingIcon = false;
  bool _confirmingDiscard = false;

  bool get _isDirty =>
      _nameDirty ||
      _type != widget.initialType ||
      _iconKey != (_original?.iconKey ?? FinanceCategoryIcons.genericKey);

  bool get _editing => widget.original != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _nameChanged(String value) {
    final hasInput = _editing
        ? value.trim() != _original!.name
        : value.isNotEmpty;
    if (_nameDirty == hasInput && _nameConflict == null && !_saveFailed) {
      return;
    }
    setState(() {
      _nameDirty = hasInput;
      _nameConflict = null;
      _saveFailed = false;
    });
  }

  Future<void> _pickIcon() async {
    if (!mounted || _pickingIcon || _saving || _confirmingDiscard) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    _pickingIcon = true;
    FocusScope.of(context).unfocus();
    try {
      final selection = await FinanceCategoryIconPicker.show(
        context,
        selectedKey: _iconKey,
      );
      if (!mounted ||
          lifecycle.isClosing ||
          selection == null ||
          selection == _iconKey) {
        return;
      }
      setState(() => _iconKey = selection);
    } finally {
      _pickingIcon = false;
    }
  }

  Future<void> _leave({bool reload = false}) async {
    if (!mounted ||
        _saving ||
        _pickingIcon ||
        _confirmingDiscard ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    if (!_isDirty && !reload) {
      Navigator.of(context).pop();
      return;
    }

    _confirmingDiscard = true;
    FocusScope.of(context).unfocus();
    try {
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) {
          void finish(bool discard) {
            if (ModalRoute.of(dialogContext)?.isCurrent == true) {
              Navigator.of(dialogContext).pop(discard);
            }
          }

          return ResponsiveAlertDialog(
            title: Text(reload ? 'Reload category?' : 'Discard changes?'),
            content: Text(
              reload
                  ? 'Reload the latest category and discard this draft.'
                  : 'Your unsaved category changes will be lost.',
            ),
            actions: [
              TextButton(
                onPressed: () => finish(false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => finish(true),
                child: Text(reload ? 'Discard and reload' : 'Discard changes'),
              ),
            ],
          );
        },
      );
      if (mounted &&
          !lifecycle.isClosing &&
          discard == true &&
          ModalRoute.of(context)?.isCurrent == true) {
        if (reload) {
          await _reload(lifecycle);
        } else {
          Navigator.of(context).pop();
        }
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  Future<void> _reload(UserSessionLifecycle lifecycle) async {
    setState(() {
      _saving = true;
      _reloadFailed = false;
    });
    try {
      final latest = await ref
          .read(financeCategoryNotifierProvider.notifier)
          .getCategoryById(_original!.id);
      if (!mounted || lifecycle.isClosing) return;
      setState(() {
        if (latest == null || latest.isArchived) {
          _editIssue = latest == null
              ? FinanceCategoryUpdateIssue.missing
              : FinanceCategoryUpdateIssue.archived;
          return;
        }
        _original = latest;
        _name.text = latest.name;
        _iconKey = latest.iconKey;
        _nameDirty = false;
        _nameConflict = null;
        _saveFailed = false;
        _editIssue = null;
      });
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _reloadFailed = true);
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!mounted || _saving || _pickingIcon || _confirmingDiscard) return;
    if (_editing && (!_isDirty || _editIssue != null)) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing ||
        ref.read(financeCategoryNotifierProvider).isMutating) {
      return;
    }
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      await _revealNameError(lifecycle);
      return;
    }
    setState(() {
      _saving = true;
      _nameConflict = null;
      _saveFailed = false;
    });

    final FinanceCategory committed;
    try {
      final notifier = ref.read(financeCategoryNotifierProvider.notifier);
      final original = _original;
      if (original == null) {
        final now = ref.read(financeCategoryClockProvider)();
        committed = await notifier.createCategory(
          FinanceCategory(
            id: const Uuid().v4(),
            name: _name.text,
            type: _type,
            iconKey: _iconKey,
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else {
        committed = await notifier.updateCategory(
          original.copyWith(name: _name.text, iconKey: _iconKey),
        );
      }
    } catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      final conflict = switch (error) {
        FinanceCategoryValidationError.duplicateNameAndType =>
          'An active category already has this name and type.',
        FinanceCategoryValidationError.archivedDuplicateNameAndType =>
          'An archived category already has this name and type.',
        _ => null,
      };
      setState(() {
        _saving = false;
        _nameConflict = conflict;
        _editIssue = error is FinanceCategoryUpdateError ? error.issue : null;
        _saveFailed = conflict == null && _editIssue == null;
      });
      if (conflict != null) await _revealNameError(lifecycle);
      return;
    }

    if (mounted && !lifecycle.isClosing) {
      Navigator.of(context).pop(committed);
    }
  }

  Future<void> _revealNameError(UserSessionLifecycle lifecycle) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || lifecycle.isClosing) return;
    final field = _nameField.currentContext;
    if (field != null && field.mounted) await Scrollable.ensureVisible(field);
  }

  @override
  Widget build(BuildContext context) {
    final colors = FinanceDashboardColors.of(context);
    final theme = Theme.of(context);
    final icon = FinanceCategoryIcons.forKey(_iconKey);
    final editMessage = switch (_editIssue) {
      FinanceCategoryUpdateIssue.stale =>
        'This category changed. Reload the latest values before saving.',
      FinanceCategoryUpdateIssue.archived =>
        'This category is archived. Restore it before editing.',
      FinanceCategoryUpdateIssue.missing =>
        'This category is no longer available.',
      null => null,
      _ => 'Could not update this category. Reload the latest values.',
    };
    return PopScope<FinanceCategory>(
      canPop: !_saving && !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: colors.page,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Row(
                        spacing: 10,
                        children: [
                          BackButton(color: colors.text, onPressed: _leave),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                _editing ? 'Edit Category' : 'Add Category',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  color: colors.text,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      TextFormField(
                        key: _nameField,
                        controller: _name,
                        enabled: !_saving,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        onChanged: _nameChanged,
                        autovalidateMode:
                            AutovalidateMode.onUserInteractionIfError,
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Enter a category name.'
                            : null,
                        forceErrorText: _nameConflict,
                        decoration: InputDecoration(
                          labelText: 'Category name',
                          filled: true,
                          fillColor: colors.surface,
                          border: financeInputBorder(
                            BorderSide(color: colors.selected),
                          ),
                          focusedBorder: financeInputBorder(
                            BorderSide(color: colors.accent, width: 2),
                          ),
                          errorMaxLines: 4,
                        ),
                      ),
                      if (_editing)
                        InputDecorator(
                          decoration: const InputDecoration(
                            labelText: 'Category type',
                          ),
                          child: Text(
                            _type == FinanceCategoryType.income
                                ? 'Income'
                                : 'Expense',
                          ),
                        )
                      else
                        SegmentedButton<FinanceCategoryType>(
                          showSelectedIcon: false,
                          expandedInsets: EdgeInsets.zero,
                          segments: const [
                            ButtonSegment(
                              value: FinanceCategoryType.expense,
                              label: Text('Expense'),
                            ),
                            ButtonSegment(
                              value: FinanceCategoryType.income,
                              label: Text('Income'),
                            ),
                          ],
                          selected: {_type},
                          onSelectionChanged: _saving
                              ? null
                              : (values) {
                                  if (_type == values.single) return;
                                  setState(() {
                                    _type = values.single;
                                    _nameConflict = null;
                                    _saveFailed = false;
                                  });
                                },
                        ),
                      FilledButton.tonal(
                        onPressed: _saving ? null : _pickIcon,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.surface,
                          foregroundColor: colors.text,
                          minimumSize: const Size(48, 56),
                          padding: const EdgeInsets.all(12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Row(
                          spacing: 12,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                color: icon.accent.withValues(alpha: 0.18),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(9),
                                child: Icon(
                                  icon.icon,
                                  color: icon.foreground(theme.brightness),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Choose icon'),
                                  Text(
                                    icon.label,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.detail,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                      if (_saveFailed)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            'Could not save the category. Try again.',
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      if (editMessage != null)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _reloadFailed
                                ? 'Could not reload this category. Your draft is still here.'
                                : editMessage,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      if (_editIssue != null &&
                          _editIssue != FinanceCategoryUpdateIssue.missing &&
                          _editIssue != FinanceCategoryUpdateIssue.archived)
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => _leave(reload: true),
                          child: const Text('Reload latest'),
                        ),
                      FilledButton(
                        onPressed:
                            _saving ||
                                (_editing && (!_isDirty || _editIssue != null))
                            ? null
                            : _save,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 52),
                          backgroundColor: colors.accent,
                          foregroundColor: colors.onAccent,
                        ),
                        child: _saving
                            ? Semantics(
                                liveRegion: true,
                                child: const Text('Saving category…'),
                              )
                            : Text(_editing ? 'Save Changes' : 'Save Category'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
