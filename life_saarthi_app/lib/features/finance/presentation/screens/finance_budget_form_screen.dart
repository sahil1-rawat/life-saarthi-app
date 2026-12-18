import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_budget.dart';
import '../../data/models/finance_enums.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_budget_provider.dart';
import '../providers/finance_category_notifier.dart';
import '../widgets/finance_ui.dart';

String financeBudgetErrorMessage(
  FinanceBudgetError error,
) => switch (error.issue) {
  FinanceBudgetIssue.invalidLimit =>
    'Enter a positive limit with up to two decimal places.',
  FinanceBudgetIssue.readOnlyMonth => 'Only the current month can be changed.',
  FinanceBudgetIssue.ineligibleCategory => 'Choose an active expense category.',
  FinanceBudgetIssue.duplicateSlot =>
    'This month already has a budget for that scope. Edit or restore its existing budget.',
  FinanceBudgetIssue.duplicateId ||
  FinanceBudgetIssue.missing ||
  FinanceBudgetIssue.stale =>
    'The budget changed. Reopen it to review the latest version.',
  FinanceBudgetIssue.archived =>
    'Restore this budget before changing its limit.',
};

class FinanceBudgetFormScreen extends ConsumerStatefulWidget {
  const FinanceBudgetFormScreen({
    super.key,
    required this.month,
    this.original,
  });

  final DateTime month;
  final FinanceBudget? original;

  @override
  ConsumerState<FinanceBudgetFormScreen> createState() =>
      _FinanceBudgetFormScreenState();
}

class _FinanceBudgetFormScreenState
    extends ConsumerState<FinanceBudgetFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _draftId = const Uuid().v4();
  late final TextEditingController _limit;
  bool _categoryScope = false;
  String? _category;
  String? _feedback;
  bool _saving = false;
  bool _confirming = false;

  int? get _limitPaise =>
      MoneyUtils.tryParseRupees(_limit.text, allowZero: false);
  bool get _dirty {
    final original = widget.original;
    return original != null
        ? _limitPaise != original.limitPaise
        : _limit.text.trim().isNotEmpty || _categoryScope;
  }

  @override
  void initState() {
    super.initState();
    final original = widget.original;
    _limit = TextEditingController(
      text: original == null
          ? ''
          : MoneyUtils.toPlainRupees(original.limitPaise),
    );
  }

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _confirmDiscard() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving || _confirming || lifecycle.isClosing) return;
    _confirming = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: const Text('Discard budget changes?'),
          content: const Text('Your unsaved budget changes will be lost.'),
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
      if (discard == true && mounted && !lifecycle.isClosing) {
        Navigator.of(context).pop();
      }
    } finally {
      _confirming = false;
    }
  }

  Future<void> _save() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _confirming ||
        lifecycle.isClosing ||
        _formKey.currentState?.validate() != true) {
      return;
    }
    final limit = _limitPaise!;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _feedback = null;
    });
    var committed = false;
    try {
      final repository = ref.read(financeBudgetRepositoryProvider);
      final original = widget.original;
      final saved = original == null
          ? await repository.createBudget(
              id: _draftId,
              month: widget.month,
              limitPaise: limit,
              categoryId: _category,
            )
          : await repository.updateLimit(
              original.id,
              limitPaise: limit,
              expectedUpdatedAt: original.updatedAt,
            );
      committed = true;
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(saved);
    } on FinanceBudgetError catch (error) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _feedback = financeBudgetErrorMessage(error));
        if (const {
          FinanceBudgetIssue.stale,
          FinanceBudgetIssue.missing,
          FinanceBudgetIssue.archived,
          FinanceBudgetIssue.duplicateSlot,
        }.contains(error.issue)) {
          ref.invalidate(financeBudgetProgressProvider(widget.month));
        }
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _feedback = 'Could not save the budget. Try again.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing && !committed) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.original;
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((state) => state.categories),
    );
    final available = categories
        .where(
          (category) =>
              category.type == FinanceCategoryType.expense &&
              !category.isArchived,
        )
        .toList();
    final originalCategory = original?.categoryId;
    final scopeName = originalCategory == null
        ? 'Overall spending'
        : categories
                  .where((item) => item.id == originalCategory)
                  .firstOrNull
                  ?.name ??
              'Expense category';
    final selected = available.any((item) => item.id == _category)
        ? _category
        : null;

    return PopScope<FinanceBudget>(
      canPop: !_saving && !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(original == null ? 'Add budget' : 'Edit budget'),
        ),
        body: FinanceFormLayout(
          formKey: _formKey,
          message: _feedback,
          action: FilledButton(
            onPressed: _saving || (original != null && !_dirty) ? null : _save,
            child: Text(_saving ? 'Saving budget…' : 'Save budget'),
          ),
          children: [
            Text(
              MaterialLocalizations.of(context).formatMonthYear(widget.month),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (original == null) ...[
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Overall spending'),
                    selected: !_categoryScope,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() {
                            _categoryScope = false;
                            _category = null;
                          }),
                  ),
                  ChoiceChip(
                    showCheckmark: false,
                    label: const Text('Expense category'),
                    selected: _categoryScope,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _categoryScope = true),
                  ),
                ],
              ),
              if (_categoryScope)
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: financeFieldDecoration(
                    context,
                    'Expense category',
                    Icons.category_outlined,
                  ),
                  items: [
                    for (final category in available)
                      DropdownMenuItem(
                        value: category.id,
                        child: Text(
                          category.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (category) => setState(() => _category = category),
                  autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                  validator: (_) => selected == null
                      ? 'Choose an active expense category.'
                      : null,
                ),
            ] else
              Text(scopeName),
            TextFormField(
              controller: _limit,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: financeFieldDecoration(
                context,
                'Limit (₹)',
                Icons.account_balance_wallet_outlined,
                amount: true,
              ),
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              validator: (input) {
                if (input == null || input.trim().isEmpty) {
                  return 'Enter a positive limit with up to two decimal places.';
                }
                try {
                  MoneyUtils.parseRupees(input, allowZero: false);
                  return null;
                } on FormatException catch (error) {
                  return error.message;
                }
              },
              onChanged: (_) => setState(() => _feedback = null),
            ),
          ],
        ),
      ),
    );
  }
}
