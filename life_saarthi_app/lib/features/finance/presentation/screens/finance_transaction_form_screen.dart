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
import '../providers/finance_transaction_history_provider.dart';
import '../widgets/finance_completed_date_picker.dart';
import '../widgets/finance_ui.dart';

class FinanceTransactionFormScreen extends ConsumerStatefulWidget {
  const FinanceTransactionFormScreen({
    super.key,
    this.accountId,
    this.original,
    this.initialType = FinanceTransactionType.expense,
  });

  final String? accountId;
  final FinanceTransaction? original;
  final FinanceTransactionType initialType;

  @override
  ConsumerState<FinanceTransactionFormScreen> createState() =>
      _FinanceTransactionFormScreenState();
}

class _FinanceTransactionFormScreenState
    extends ConsumerState<FinanceTransactionFormScreen> {
  final _form = GlobalKey<FormState>();
  late FinanceTransaction? _original = widget.original;
  late final _amount = TextEditingController(
    text: _original == null
        ? null
        : MoneyUtils.toPlainRupees(_original!.amountPaise),
  );
  late final _note = TextEditingController(text: _original?.note);
  late final DateTime _today = ref
      .read(financeTransactionClockProvider)()
      .toLocal();
  DateTime get _initialDate => _original?.transactionDate.toLocal() ?? _today;
  String? get _initialAccountId => _original?.accountId ?? widget.accountId;
  late String? _accountId = _initialAccountId;
  late String? _categoryId = _original?.categoryId;
  late DateTime _date = _initialDate;
  late FinanceTransactionType _type = _original?.type ?? widget.initialType;
  FinanceTransaction? _initialDraft;
  String? _error;
  bool _textDirty = false;
  bool _noteDirty = false;
  bool _saving = false;
  bool _pickingDate = false;
  bool _confirmingDiscard = false;
  bool _stale = false;
  bool _forceNoteOnly = false;
  bool _missing = false;

  String? get _noteValue {
    if (_note.text == (_original?.note ?? '')) return _original?.note;
    return _note.text.trim().isEmpty ? null : _note.text;
  }

  bool get _dirty =>
      _textDirty ||
      _accountId != _initialAccountId ||
      _categoryId != _original?.categoryId ||
      _type != (_original?.type ?? widget.initialType) ||
      !DateUtils.isSameDay(_date, _initialDate);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _textChanged(String _) {
    final original = _original;
    final dirty = original == null
        ? _amount.text.isNotEmpty || _noteValue != null
        : MoneyUtils.tryParseRupees(_amount.text, allowZero: false) !=
                  original.amountPaise ||
              _noteValue != original.note;
    final noteDirty = _noteValue != original?.note;
    if (dirty != _textDirty || noteDirty != _noteDirty || _error != null) {
      setState(() {
        _textDirty = dirty;
        _noteDirty = noteDirty;
        _error = null;
      });
    }
  }

  Future<void> _leave({bool reload = false}) async {
    if (_saving ||
        _pickingDate ||
        _confirmingDiscard ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_dirty && !reload) {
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
          title: Text(reload ? 'Reload transaction?' : 'Discard changes?'),
          content: const Text('Your unsaved transaction changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(reload ? 'Discard and reload' : 'Discard changes'),
            ),
          ],
        ),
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

  Future<void> _pickDate() async {
    if (_saving || _pickingDate || _confirmingDiscard) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    final today = DateUtils.dateOnly(
      ref.read(financeTransactionClockProvider)().toLocal(),
    );
    final first = earliestCompletedDate(
      ref
          .read(financeAccountNotifierProvider)
          .activeAccounts
          .where((account) => account.id == _accountId)
          .map((account) => account.openingBalanceDate),
    );
    if (today.isBefore(first)) {
      setState(() => _error = 'No eligible date exists for this account yet.');
      return;
    }
    _pickingDate = true;
    FocusScope.of(context).unfocus();
    try {
      final picked = await showFinanceCompletedDatePicker(
        context: context,
        selected: _date,
        today: today,
        first: first,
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

  Future<void> _reload(UserSessionLifecycle lifecycle) async {
    final original = _original!;
    setState(() => _saving = true);
    try {
      final latest = await ref
          .read(financeTransactionRepositoryProvider)
          .getTransactionById(original.id);
      if (!mounted || lifecycle.isClosing) return;
      if (latest == null) {
        setState(() {
          _missing = true;
          _error = 'This transaction is no longer available.';
        });
        return;
      }
      ref.invalidate(financeTransactionDependentsProvider(latest.id));
      setState(() {
        _original = latest;
        _accountId = latest.accountId;
        _categoryId = latest.categoryId;
        _date = latest.transactionDate.toLocal();
        _amount.text = MoneyUtils.toPlainRupees(latest.amountPaise);
        _note.text = latest.note ?? '';
        _textDirty = false;
        _noteDirty = false;
        _error = null;
        _stale = false;
        _forceNoteOnly = false;
      });
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _error = 'Unable to reload the transaction. Try again.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _saving = false);
    }
  }

  Future<void> _save({required bool noteOnly}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _pickingDate ||
        _confirmingDiscard ||
        lifecycle.isClosing ||
        _stale ||
        _missing) {
      return;
    }
    final original = _original;
    if (original != null && !_dirty) {
      Navigator.of(context).pop();
      return;
    }
    if (!_form.currentState!.validate()) {
      setState(() => _error = 'Review the highlighted fields.');
      return;
    }
    final account = ref
        .read(financeAccountNotifierProvider)
        .accounts
        .where((account) => account.id == _accountId)
        .firstOrNull;
    if (!noteOnly) {
      if (account == null || account.isArchived) return;
      if ((original == null ||
              account.id != original.accountId ||
              !DateUtils.isSameDay(_date, _initialDate)) &&
          FinanceDateUtils.isAfterLocalToday(
            account.openingBalanceDate,
            ref.read(financeTransactionClockProvider)(),
          )) {
        setState(
          () => _error = 'No eligible date exists for this account yet.',
        );
        return;
      }
      if ((original == null ||
              account.id != original.accountId ||
              !DateUtils.isSameDay(_date, _initialDate)) &&
          FinanceDateUtils.dateOnly(
            _date,
          ).isBefore(account.openingBalanceDate)) {
        setState(
          () => _error = 'Choose a date on or after the account opening date.',
        );
        return;
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    final repository = ref.read(financeTransactionRepositoryProvider);
    try {
      final amount = noteOnly
          ? original!.amountPaise
          : MoneyUtils.parseRupees(_amount.text, allowZero: false);
      final note = _noteValue;
      final date =
          original != null &&
              (noteOnly || DateUtils.isSameDay(_date, _initialDate))
          ? original.transactionDate
          : _date;
      final accountId = noteOnly ? original!.accountId : _accountId!;
      final categoryId = noteOnly ? original!.categoryId! : _categoryId!;
      final financialChange =
          original == null ||
          amount != original.amountPaise ||
          accountId != original.accountId ||
          categoryId != original.categoryId ||
          date.millisecondsSinceEpoch !=
              original.transactionDate.millisecondsSinceEpoch;
      if (financialChange &&
          FinanceDateUtils.isAfterLocalToday(
            date.toLocal(),
            ref.read(financeTransactionClockProvider)(),
          )) {
        setState(
          () => _error = 'Choose a transaction date on or before today.',
        );
        return;
      }
      final draft =
          original ??
          (_initialDraft ??= repository.newTransactionDraft(
            accountId: accountId,
            categoryId: categoryId,
            type: _type,
            amountPaise: amount,
            transactionDate: date,
            note: note,
          ));
      final proposed = FinanceTransaction(
        id: draft.id,
        accountId: accountId,
        categoryId: categoryId,
        type: _type,
        amountPaise: amount,
        transactionDate: date,
        createdAt: draft.createdAt,
        updatedAt: draft.updatedAt,
        note: note,
      );
      final saved = await (original == null
          ? repository.createTransaction(proposed)
          : repository.updateTransaction(proposed));
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(saved);
    } on FinanceTransactionError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      switch (error.issue) {
        case FinanceTransactionIssue.accountMissing:
        case FinanceTransactionIssue.accountArchived:
          await ref.read(financeAccountNotifierProvider.notifier).refresh();
        case FinanceTransactionIssue.categoryMissing:
        case FinanceTransactionIssue.categoryArchived:
          await ref.read(financeCategoryNotifierProvider.notifier).refresh();
        default:
          break;
      }
      if (mounted && !lifecycle.isClosing) {
        setState(() {
          _stale = error.issue == FinanceTransactionIssue.stale;
          _missing = error.issue == FinanceTransactionIssue.missing;
          if (original != null &&
              error.issue == FinanceTransactionIssue.referenced) {
            _forceNoteOnly = true;
          }
          _error = switch (error.issue) {
            FinanceTransactionIssue.stale =>
              'This transaction changed. Reload it before saving.',
            FinanceTransactionIssue.missing =>
              'This transaction is no longer available.',
            FinanceTransactionIssue.referenced =>
              'This transaction is referenced by another entry. You can save a note only.',
            FinanceTransactionIssue.accountMissing ||
            FinanceTransactionIssue.accountArchived =>
              'This account is no longer available.',
            FinanceTransactionIssue.categoryMissing ||
            FinanceTransactionIssue.categoryArchived ||
            FinanceTransactionIssue.categoryTypeMismatch =>
              'This category is no longer eligible.',
            FinanceTransactionIssue.futureDate =>
              'Choose a transaction date on or before today.',
            FinanceTransactionIssue.beforeOpeningDate =>
              'Choose a date on or after the account opening date.',
            FinanceTransactionIssue.duplicate =>
              'A transaction with this identity already exists. Check history before trying again.',
            _ => 'Unable to save the transaction. Try again.',
          };
        });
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
    final original = _original;
    final dependents = original == null
        ? null
        : ref.watch(financeTransactionDependentsProvider(original.id));
    final historicalAccount = accounts
        .where((account) => account.id == original?.accountId)
        .firstOrNull;
    final historicalCategory = categories
        .where((category) => category.id == original?.categoryId)
        .firstOrNull;
    final noteOnly =
        original != null &&
        (_forceNoteOnly ||
            historicalAccount?.isArchived == true ||
            historicalCategory?.isArchived == true ||
            dependents?.asData?.value == true);
    final checking = dependents?.isLoading == true;
    final cannotCheck = dependents?.hasError == true;
    final fieldsLocked = _saving || noteOnly || checking || cannotCheck;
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
          title: Text(
            original == null ? 'Add transaction' : 'Edit transaction',
          ),
          leading: BackButton(onPressed: _leave),
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Form(
                key: _form,
                // Keep all inputs registered with Form at short IME heights.
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FinanceSurface(
                        emphasized: true,
                        child: TextFormField(
                          controller: _amount,
                          enabled: !fieldsLocked,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          style: Theme.of(context).textTheme.headlineSmall,
                          decoration: financeFieldDecoration(
                            context,
                            'Amount (₹)',
                            Icons.currency_rupee,
                          ),
                          onChanged: _textChanged,
                          validator: (value) {
                            if (noteOnly) return null;
                            try {
                              MoneyUtils.parseRupees(
                                value ?? '',
                                allowZero: false,
                              );
                              return null;
                            } on FormatException catch (error) {
                              return error.message;
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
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
                              onSelected: _saving || original != null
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
                        decoration: financeFieldDecoration(
                          context,
                          'Account',
                          Icons.account_balance_wallet_outlined,
                        ),
                        items: activeAccounts.map(_accountOption).toList(),
                        onChanged: fieldsLocked
                            ? null
                            : (id) => setState(() {
                                _accountId = id;
                                _error = null;
                              }),
                        validator: (id) => !noteOnly && id == null
                            ? 'Choose an active account.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey((
                          'category',
                          _type,
                          selectedCategory?.id,
                        )),
                        initialValue: selectedCategory?.id,
                        isExpanded: true,
                        decoration: financeFieldDecoration(
                          context,
                          'Category',
                          Icons.category_outlined,
                        ),
                        items: eligible.map(_categoryOption).toList(),
                        onChanged: fieldsLocked
                            ? null
                            : (id) => setState(() {
                                _categoryId = id;
                                _error = null;
                              }),
                        validator: (id) => !noteOnly && id == null
                            ? 'Choose an eligible category.'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        style: financeOutlineStyle(context),
                        onPressed: fieldsLocked ? null : _pickDate,
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          'Transaction date · ${MaterialLocalizations.of(context).formatShortDate(_date)}',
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
                        decoration: financeFieldDecoration(
                          context,
                          'Note (optional)',
                          Icons.notes_outlined,
                        ),
                        onChanged: _textChanged,
                      ),
                      if (noteOnly) ...[
                        Text(
                          'Account: ${historicalAccount?.name ?? 'Unavailable'}',
                        ),
                        Text(
                          'Category: ${historicalCategory?.name ?? 'Unavailable'}',
                        ),
                        const Text(
                          'Only the note can be changed for this transaction.',
                        ),
                      ],
                      if (checking)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Checking transaction references',
                        ),
                      if (cannotCheck)
                        TextButton(
                          onPressed: () => ref.invalidate(
                            financeTransactionDependentsProvider(original!.id),
                          ),
                          child: const Text(
                            'Retry checking transaction references',
                          ),
                        ),
                      if (_stale && !_missing)
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => _leave(reload: true),
                          child: const Text('Reload transaction'),
                        ),
                      if (!noteOnly &&
                          (activeAccounts.isEmpty || eligible.isEmpty))
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text(
                            'An active account and an eligible category are required.',
                          ),
                        ),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(error),
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed:
                            _saving ||
                                _missing ||
                                _stale ||
                                checking ||
                                cannotCheck ||
                                (noteOnly && !_noteDirty)
                            ? null
                            : () => _save(noteOnly: noteOnly),
                        child: Text(
                          _saving
                              ? 'Saving…'
                              : noteOnly
                              ? 'Save note only'
                              : _type == FinanceTransactionType.income
                              ? 'Save Income'
                              : 'Save Expense',
                        ),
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
