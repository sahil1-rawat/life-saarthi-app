import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_category.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_category_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';

class FinanceTransactionFormScreen extends ConsumerStatefulWidget {
  const FinanceTransactionFormScreen({super.key, this.accountId});

  final String? accountId;

  @override
  ConsumerState<FinanceTransactionFormScreen> createState() =>
      _FinanceTransactionFormScreenState();
}

class _FinanceTransactionFormScreenState
    extends ConsumerState<FinanceTransactionFormScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late final DateTime _initialDate = ref
      .read(financeTransactionClockProvider)()
      .toLocal();
  late final String? _initialAccountId = widget.accountId;
  late String? _accountId = _initialAccountId;
  String? _categoryId;
  late DateTime _date = _initialDate;
  FinanceTransactionType _type = FinanceTransactionType.expense;
  FinanceTransaction? _initialDraft;
  String? _error;
  bool _textDirty = false;
  bool _saving = false;
  bool _pickingDate = false;
  bool _confirmingDiscard = false;

  bool get _dirty =>
      _textDirty ||
      _accountId != _initialAccountId ||
      _categoryId != null ||
      _type != FinanceTransactionType.expense ||
      !DateUtils.isSameDay(_date, _initialDate);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _textChanged(String _) {
    final dirty = _amount.text.isNotEmpty || _note.text.isNotEmpty;
    if (dirty != _textDirty || _error != null) {
      setState(() {
        _textDirty = dirty;
        _error = null;
      });
    }
  }

  Future<void> _leave() async {
    if (_saving ||
        _pickingDate ||
        _confirmingDiscard ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    _confirmingDiscard = true;
    FocusScope.of(context).unfocus();
    try {
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('Your unsaved transaction changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Discard changes'),
            ),
          ],
        ),
      );
      if (mounted &&
          !lifecycle.isClosing &&
          discard == true &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  Future<void> _pickDate() async {
    if (_saving || _pickingDate || _confirmingDiscard) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    _pickingDate = true;
    FocusScope.of(context).unfocus();
    try {
      final picked = await showDatePicker(
        context: context,
        useRootNavigator: false,
        initialDate: _date,
        currentDate: _initialDate,
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
      );
      if (!mounted ||
          lifecycle.isClosing ||
          picked == null ||
          DateUtils.isSameDay(picked, _date)) {
        return;
      }
      setState(() {
        _date = DateUtils.isSameDay(picked, _initialDate)
            ? _initialDate
            : picked;
        _error = null;
      });
    } finally {
      _pickingDate = false;
    }
  }

  Future<void> _save() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _pickingDate ||
        _confirmingDiscard ||
        lifecycle.isClosing ||
        !_form.currentState!.validate()) {
      return;
    }
    final account = ref
        .read(financeAccountNotifierProvider)
        .accounts
        .where((account) => account.id == _accountId)
        .firstOrNull;
    if (account == null || account.isArchived) return;
    if (FinanceDateUtils.dateOnly(_date).isBefore(account.openingBalanceDate)) {
      setState(
        () => _error = 'Choose a date on or after the account opening date.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    final repository = ref.read(financeTransactionRepositoryProvider);
    try {
      final amount = MoneyUtils.parseRupees(_amount.text, allowZero: false);
      final note = _note.text.trim().isEmpty ? null : _note.text;
      final draft = _initialDraft ??= repository.newTransactionDraft(
        accountId: _accountId!,
        categoryId: _categoryId!,
        type: _type,
        amountPaise: amount,
        transactionDate: _date,
        note: note,
      );
      final saved = await repository.createTransaction(
        FinanceTransaction(
          id: draft.id,
          accountId: _accountId!,
          categoryId: _categoryId!,
          type: _type,
          amountPaise: amount,
          transactionDate: _date,
          createdAt: draft.createdAt,
          updatedAt: draft.updatedAt,
          note: note,
        ),
      );
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(saved);
    } on FinanceTransactionError catch (error) {
      if (mounted && !lifecycle.isClosing) {
        setState(
          () => _error = switch (error.issue) {
            FinanceTransactionIssue.accountMissing ||
            FinanceTransactionIssue.accountArchived =>
              'This account is no longer available. Choose an active account.',
            FinanceTransactionIssue.categoryMissing ||
            FinanceTransactionIssue.categoryArchived ||
            FinanceTransactionIssue.categoryTypeMismatch =>
              'This category is no longer eligible. Choose another category.',
            FinanceTransactionIssue.beforeOpeningDate =>
              'Choose a date on or after the account opening date.',
            FinanceTransactionIssue.duplicate =>
              'A transaction with this identity already exists. Check history before trying again.',
            _ => 'Unable to save the transaction. Try again.',
          },
        );
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _error = 'Unable to save the transaction. Try again.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(
      financeAccountNotifierProvider.select((s) => s.accounts),
    );
    final categories = ref.watch(
      financeCategoryNotifierProvider.select((s) => s.categories),
    );
    final activeAccounts = accounts
        .where((account) => !account.isArchived)
        .toList();
    final categoryType = _type == FinanceTransactionType.income
        ? FinanceCategoryType.income
        : FinanceCategoryType.expense;
    final eligible = categories
        .where(
          (category) => !category.isArchived && category.type == categoryType,
        )
        .toList();
    final selectedAccount = activeAccounts
        .where((account) => account.id == _accountId)
        .firstOrNull;
    final selectedCategory = eligible
        .where((category) => category.id == _categoryId)
        .firstOrNull;
    return PopScope<FinanceTransaction>(
      canPop: !_dirty && !_saving && !_pickingDate,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Add transaction'),
          leading: BackButton(onPressed: _leave),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Form(
                key: _form,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (type, label) in [
                          (FinanceTransactionType.income, 'Income'),
                          (FinanceTransactionType.expense, 'Expense'),
                        ])
                          ChoiceChip(
                            label: Text(label),
                            selected: _type == type,
                            onSelected: _saving
                                ? null
                                : (selected) {
                                    if (!selected || type == _type) return;
                                    setState(() {
                                      _type = type;
                                      _categoryId = null;
                                      _error = null;
                                    });
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('account', selectedAccount?.id)),
                      initialValue: selectedAccount?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Account'),
                      items: activeAccounts.map(_accountOption).toList(),
                      onChanged: _saving
                          ? null
                          : (id) => setState(() {
                              _accountId = id;
                              _error = null;
                            }),
                      validator: (id) =>
                          id == null ? 'Choose an active account.' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('category', _type, selectedCategory?.id)),
                      initialValue: selectedCategory?.id,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: eligible.map(_categoryOption).toList(),
                      onChanged: _saving
                          ? null
                          : (id) => setState(() {
                              _categoryId = id;
                              _error = null;
                            }),
                      validator: (id) =>
                          id == null ? 'Choose an eligible category.' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _amount,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount (₹)',
                      ),
                      onChanged: _textChanged,
                      validator: (value) {
                        try {
                          MoneyUtils.parseRupees(value ?? '', allowZero: false);
                          return null;
                        } on FormatException catch (error) {
                          return error.message;
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _pickDate,
                      icon: const Icon(Icons.calendar_today_outlined),
                      label: Text(
                        'Transaction date · ${MaterialLocalizations.of(context).formatMediumDate(_date)}',
                      ),
                    ),
                    if (selectedAccount != null &&
                        FinanceDateUtils.dateOnly(
                          _date,
                        ).isBefore(selectedAccount.openingBalanceDate))
                      const Text('Date is before the account opening date.'),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _note,
                      enabled: !_saving,
                      minLines: 1,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                      ),
                      onChanged: _textChanged,
                    ),
                    if (activeAccounts.isEmpty || eligible.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          'An active account and an eligible category are required.',
                        ),
                      ),
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(liveRegion: true, child: Text(error)),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving…' : 'Save transaction'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  DropdownMenuItem<String> _accountOption(FinanceAccount account) =>
      DropdownMenuItem(
        value: account.id,
        child: Text(account.name, overflow: TextOverflow.ellipsis),
      );

  DropdownMenuItem<String> _categoryOption(FinanceCategory category) =>
      DropdownMenuItem(
        value: category.id,
        child: Text(category.name, overflow: TextOverflow.ellipsis),
      );
}
