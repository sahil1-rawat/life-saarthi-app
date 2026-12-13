import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_dashboard_colors.dart';

class FinanceTransferFormScreen extends ConsumerStatefulWidget {
  const FinanceTransferFormScreen({super.key, this.sourceId});
  final String? sourceId;

  @override
  ConsumerState<FinanceTransferFormScreen> createState() =>
      _FinanceTransferFormScreenState();
}

class _FinanceTransferFormScreenState
    extends ConsumerState<FinanceTransferFormScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late final _today = ref.read(financeTransactionClockProvider)().toLocal();
  late DateTime _date = _today;
  late String? _from = widget.sourceId;
  String? _to;
  FinanceTransaction? _draft;
  bool _saving = false;
  bool _textDirty = false;
  bool _modal = false;
  String? _notice;

  bool get _dirty =>
      _from != widget.sourceId ||
      _to != null ||
      _textDirty ||
      !DateUtils.isSameDay(_date, _today);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onTextChanged(String _) {
    final dirty = _amount.text.isNotEmpty || _note.text.trim().isNotEmpty;
    if (dirty != _textDirty) setState(() => _textDirty = dirty);
  }

  Future<void> _leave() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _modal ||
        lifecycle.isClosing ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_dirty) {
      Navigator.of(context).pop();
      return;
    }
    _modal = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: const Text('Discard transfer?'),
          content: const Text('Your unsaved changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (mounted && !lifecycle.isClosing && discard == true) {
        Navigator.of(context).pop();
      }
    } finally {
      _modal = false;
    }
  }

  Future<void> _pickDate() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_modal || _saving || lifecycle.isClosing) return;
    _modal = true;
    try {
      final selected = await showDatePicker(
        context: context,
        useRootNavigator: false,
        initialDate: _date,
        currentDate: _today,
        firstDate: DateTime(1),
        lastDate: DateTime(9999, 12, 31),
      );
      if (mounted && !lifecycle.isClosing && selected != null) {
        setState(
          () =>
              _date = DateUtils.isSameDay(selected, _today) ? _today : selected,
        );
      }
    } finally {
      _modal = false;
    }
  }

  Future<void> _save() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving || _modal || lifecycle.isClosing) return;
    if (!_form.currentState!.validate()) {
      setState(() => _notice = 'Review the highlighted fields.');
      return;
    }
    setState(() {
      _saving = true;
      _notice = null;
    });
    FocusScope.of(context).unfocus();
    final repository = ref.read(financeTransactionRepositoryProvider);
    try {
      final amount = MoneyUtils.parseRupees(_amount.text, allowZero: false);
      final note = _note.text.trim().isEmpty ? null : _note.text;
      final draft = _draft ??= repository.newTransferDraft(
        fromAccountId: _from!,
        toAccountId: _to!,
        amountPaise: amount,
        transactionDate: _date,
        note: note,
      );
      final proposed = FinanceTransaction.fromMap({
        ...draft.toMap(),
        'account_id': _from,
        'destination_account_id': _to,
        'amount_paise': amount,
        'transaction_date_ms': _date.millisecondsSinceEpoch,
        'note': note,
      });
      final saved = await repository.createTransfer(proposed);
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(saved);
    } on FinanceTransactionError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      if (error.issue == FinanceTransactionIssue.accountArchived ||
          error.issue == FinanceTransactionIssue.accountMissing) {
        await ref.read(financeAccountNotifierProvider.notifier).refresh();
      }
      if (mounted && !lifecycle.isClosing) {
        setState(
          () => _notice = switch (error.issue) {
            FinanceTransactionIssue.accountMissing ||
            FinanceTransactionIssue.accountArchived =>
              'Choose two accounts that are still active.',
            FinanceTransactionIssue.beforeOpeningDate =>
              'Choose a date on or after both opening dates.',
            FinanceTransactionIssue.duplicate =>
              'This draft ID belongs to a different saved transfer. Check history.',
            _ => 'Unable to save the transfer. Try again.',
          },
        );
      }
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _notice = 'Unable to save the transfer. Try again.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _saving = false);
    }
  }

  Widget _picker({
    required String label,
    required List<FinanceAccount> accounts,
    required String? id,
    required String? exclude,
    required ValueChanged<String?> select,
  }) {
    final eligible = accounts
        .where((account) => account.id != exclude)
        .toList();
    final selected = eligible.any((account) => account.id == id) ? id : null;
    return DropdownButtonFormField<String>(
      key: ValueKey((label, selected)),
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final account in eligible)
          DropdownMenuItem(
            value: account.id,
            child: Text(account.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: _saving ? null : select,
      validator: (value) => value == null ? 'Choose an active account.' : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeAccountNotifierProvider);
    final accounts = state.activeAccounts;
    return PopScope<FinanceTransaction>(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: FinanceDashboardColors.of(context).page,
        appBar: AppBar(
          title: const Text('Transfer money'),
          leading: BackButton(onPressed: _leave),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      if (state.isInitialLoading)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Loading accounts',
                        )
                      else if (accounts.length < 2)
                        const Text(
                          'Two active accounts are required to transfer money.',
                        ),
                      _picker(
                        label: 'From',
                        accounts: accounts,
                        id: _from,
                        exclude: _to,
                        select: (id) => setState(() => _from = id),
                      ),
                      _picker(
                        label: 'To',
                        accounts: accounts,
                        id: _to,
                        exclude: _from,
                        select: (id) => setState(() => _to = id),
                      ),
                      TextFormField(
                        controller: _amount,
                        enabled: !_saving,
                        onChanged: _onTextChanged,
                        decoration: const InputDecoration(
                          labelText: 'Amount (₹)',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        validator: (value) {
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
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _pickDate,
                        icon: const Icon(Icons.calendar_today_outlined),
                        label: Text(
                          'Transfer date · ${MaterialLocalizations.of(context).formatShortDate(_date)}',
                        ),
                      ),
                      TextFormField(
                        controller: _note,
                        enabled: !_saving,
                        onChanged: _onTextChanged,
                        minLines: 1,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                        ),
                      ),
                      if (_notice case final notice?)
                        Semantics(liveRegion: true, child: Text(notice)),
                      FilledButton(
                        onPressed: _saving || accounts.length < 2
                            ? null
                            : _save,
                        child: Text(_saving ? 'Saving…' : 'Save transfer'),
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
