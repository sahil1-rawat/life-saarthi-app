import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_savings_goal.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_savings_provider.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_ui.dart';

const savingsScope = 'Virtual allocations';
const savingsScopeDescription =
    'Track savings here. No money is moved or reserved, and account balances stay the same.';

String savingsEventLabel(FinanceSavingsEventType type) => switch (type) {
  FinanceSavingsEventType.contribution => 'Contribution',
  FinanceSavingsEventType.release => 'Release',
  FinanceSavingsEventType.correction => 'Correction',
};

String savingsErrorMessage(FinanceSavingsError error) => switch (error.issue) {
  FinanceSavingsIssue.invalidName => 'Enter a goal name.',
  FinanceSavingsIssue.invalidTarget ||
  FinanceSavingsIssue.invalidEvent => 'Enter a valid positive amount.',
  FinanceSavingsIssue.invalidDate => 'Choose today or a future date.',
  FinanceSavingsIssue.duplicateId ||
  FinanceSavingsIssue.missing ||
  FinanceSavingsIssue.stale =>
    'This goal changed. Close the form and reopen the goal to review its latest values.',
  FinanceSavingsIssue.archived => 'This archived goal is read-only.',
  FinanceSavingsIssue.negativeAllocation =>
    'This amount would reduce the allocation below zero.',
};

class FinanceSavingsDraftScreen extends ConsumerStatefulWidget {
  const FinanceSavingsDraftScreen.goal({this.original, super.key})
    : eventGoal = null;

  const FinanceSavingsDraftScreen.event(FinanceSavingsGoal goal, {super.key})
    : eventGoal = goal,
      original = null;

  final FinanceSavingsGoal? original;
  final FinanceSavingsGoal? eventGoal;

  @override
  ConsumerState<FinanceSavingsDraftScreen> createState() =>
      _FinanceSavingsDraftScreenState();
}

class _FinanceSavingsDraftScreenState
    extends ConsumerState<FinanceSavingsDraftScreen> {
  final _form = GlobalKey<FormState>();
  late final _draftId = const Uuid().v4();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  DateTime? _date;
  FinanceSavingsEventType _event = FinanceSavingsEventType.contribution;
  bool _reduceCorrection = false;
  bool _saving = false;
  bool _confirming = false;
  bool _pickingDate = false;
  String? _error;

  bool get _isEvent => widget.eventGoal != null;
  int? get _paise => MoneyUtils.tryParseRupees(_amount.text, allowZero: false);
  bool get _dirty {
    final original = widget.original;
    if (original != null) {
      return _name.text.trim() != original.name ||
          _paise != original.targetPaise ||
          _date != original.targetDate;
    }
    return _amount.text.trim().isNotEmpty ||
        _name.text.trim().isNotEmpty ||
        _date != null ||
        _event != FinanceSavingsEventType.contribution;
  }

  @override
  void initState() {
    super.initState();
    final original = widget.original;
    _name = TextEditingController(text: original?.name);
    _amount = TextEditingController(
      text: original == null
          ? ''
          : MoneyUtils.toPlainRupees(original.targetPaise),
    );
    _date = original?.targetDate;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _discard() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving || _confirming || _pickingDate || lifecycle.isClosing) return;
    _confirming = true;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('Your unsaved savings changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted && !lifecycle.isClosing) {
        Navigator.of(context).pop();
      }
    } finally {
      _confirming = false;
    }
  }

  Future<void> _chooseDate() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_pickingDate || _saving || lifecycle.isClosing) return;
    final today = FinanceDateUtils.localDate(
      ref.read(financeTransactionClockProvider)(),
    );
    _pickingDate = true;
    try {
      final current = _date;
      final date = await showDatePicker(
        context: context,
        useRootNavigator: false,
        initialDate: current == null || current.isBefore(today)
            ? today
            : current,
        firstDate: today,
        lastDate: DateTime(9999, 12, 31),
        helpText: 'Choose target date',
      );
      if (date != null && mounted && !lifecycle.isClosing) {
        setState(() {
          _date = FinanceDateUtils.dateOnly(date);
          _error = null;
        });
      }
    } finally {
      _pickingDate = false;
    }
  }

  Future<void> _save() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _confirming ||
        _pickingDate ||
        lifecycle.isClosing ||
        _form.currentState?.validate() != true) {
      return;
    }
    final amount = _paise!;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    var committed = false;
    try {
      final repository = ref.read(financeSavingsRepositoryProvider);
      if (widget.eventGoal case final goal?) {
        final reduces =
            _event == FinanceSavingsEventType.release ||
            (_event == FinanceSavingsEventType.correction && _reduceCorrection);
        await repository.addEvent(
          id: _draftId,
          goalId: goal.id,
          type: _event,
          deltaPaise: reduces ? -amount : amount,
          expectedUpdatedAt: goal.updatedAt,
        );
      } else if (widget.original case final goal?) {
        await repository.updateGoal(
          goal.id,
          name: _name.text,
          targetPaise: amount,
          targetDate: _date,
          expectedUpdatedAt: goal.updatedAt,
        );
      } else {
        await repository.createGoal(
          id: _draftId,
          name: _name.text,
          targetPaise: amount,
          targetDate: _date,
        );
      }
      committed = true;
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(true);
    } on FinanceSavingsError catch (error) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _error = savingsErrorMessage(error));
        if (error.issue == FinanceSavingsIssue.stale ||
            error.issue == FinanceSavingsIssue.missing ||
            error.issue == FinanceSavingsIssue.archived) {
          ref.invalidate(financeSavingsGoalsProvider);
          final id = widget.original?.id ?? widget.eventGoal?.id;
          if (id != null) ref.invalidate(financeSavingsProgressProvider(id));
        }
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(
          () => _error = 'Could not save the savings changes. Try again.',
        );
      }
    } finally {
      if (mounted && !lifecycle.isClosing && !committed) {
        setState(() => _saving = false);
      }
    }
  }

  void _clearError(String _) => setState(() => _error = null);

  @override
  Widget build(BuildContext context) {
    final title = _isEvent
        ? 'Record savings event'
        : widget.original == null
        ? 'Add savings goal'
        : 'Edit savings goal';
    final date = _date;
    return PopScope<bool>(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _discard();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: FinanceFormLayout(
          formKey: _form,
          message: _error,
          action: FilledButton(
            onPressed: _saving || (widget.original != null && !_dirty)
                ? null
                : _save,
            child: Text(
              _saving
                  ? 'Saving…'
                  : _isEvent
                  ? 'Save event'
                  : 'Save goal',
            ),
          ),
          children: [
            const Text(savingsScopeDescription),
            if (_isEvent) ...[
              Text(
                widget.eventGoal!.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              DropdownButtonFormField<FinanceSavingsEventType>(
                initialValue: _event,
                isExpanded: true,
                decoration: financeFieldDecoration(
                  context,
                  'Event type',
                  Icons.tune,
                ),
                items: [
                  for (final value in FinanceSavingsEventType.values)
                    DropdownMenuItem(
                      value: value,
                      child: Text(savingsEventLabel(value)),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() {
                          _event = value;
                          _error = null;
                        });
                      },
              ),
              if (_event == FinanceSavingsEventType.correction)
                SwitchListTile(
                  title: const Text('Reduce allocation'),
                  value: _reduceCorrection,
                  onChanged: _saving
                      ? null
                      : (value) => setState(() {
                          _reduceCorrection = value;
                          _error = null;
                        }),
                ),
            ] else
              TextFormField(
                controller: _name,
                enabled: !_saving,
                textCapitalization: TextCapitalization.sentences,
                decoration: financeFieldDecoration(
                  context,
                  'Goal name',
                  Icons.flag_outlined,
                ),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                validator: (text) => text == null || text.trim().isEmpty
                    ? 'Enter a goal name.'
                    : null,
                onChanged: _clearError,
              ),
            TextFormField(
              controller: _amount,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: financeFieldDecoration(
                context,
                _isEvent ? 'Amount (₹)' : 'Target (₹)',
                Icons.savings_outlined,
                amount: true,
              ),
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              validator: (input) {
                try {
                  MoneyUtils.parseRupees(input ?? '', allowZero: false);
                  return null;
                } on FormatException catch (error) {
                  return error.message;
                }
              },
              onChanged: _clearError,
            ),
            if (!_isEvent)
              Wrap(
                spacing: FinanceSpacing.small,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _chooseDate,
                    icon: const Icon(Icons.calendar_today_outlined),
                    label: Text(
                      date == null
                          ? 'Target date (optional)'
                          : MaterialLocalizations.of(
                              context,
                            ).formatMediumDate(date),
                    ),
                  ),
                  if (date != null)
                    IconButton(
                      tooltip: 'Clear target date',
                      onPressed: _saving
                          ? null
                          : () => setState(() {
                              _date = null;
                              _error = null;
                            }),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
