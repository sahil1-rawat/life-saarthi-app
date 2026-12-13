import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_transaction.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../widgets/finance_dashboard_colors.dart';
import '../widgets/finance_account_type_tile.dart';
import '../widgets/finance_transfer_balances.dart';
import '../widgets/finance_completed_date_picker.dart';
import '../widgets/finance_ui.dart';

class FinanceTransferFormScreen extends ConsumerStatefulWidget {
  const FinanceTransferFormScreen({super.key, this.sourceId, this.original});
  final String? sourceId;
  final FinanceTransaction? original;

  @override
  ConsumerState<FinanceTransferFormScreen> createState() =>
      _FinanceTransferFormScreenState();
}

class _FinanceTransferFormScreenState
    extends ConsumerState<FinanceTransferFormScreen> {
  final _form = GlobalKey<FormState>();
  late FinanceTransaction? _original = widget.original;
  late final _amount = TextEditingController(
    text: _original == null
        ? null
        : MoneyUtils.toPlainRupees(_original!.amountPaise),
  );
  late final _note = TextEditingController(text: _original?.note);
  late final _today = ref.read(financeTransactionClockProvider)().toLocal();
  DateTime get _initialDate => _original?.transactionDate.toLocal() ?? _today;
  String? get _initialFrom => _original?.accountId ?? widget.sourceId;
  late DateTime _date = _initialDate;
  late String? _from = _initialFrom;
  late String? _to = _original?.destinationAccountId;
  FinanceTransaction? _draft;
  bool _saving = false;
  bool _textDirty = false;
  bool _noteDirty = false;
  bool _modal = false;
  bool _stale = false;
  bool _missing = false;
  bool _referenced = false;
  String? _notice;

  String? get _noteValue => _note.text == (_original?.note ?? '')
      ? _original?.note
      : _note.text.trim().isEmpty
      ? null
      : _note.text;

  bool get _dirty =>
      _from != _initialFrom ||
      _to != _original?.destinationAccountId ||
      _textDirty ||
      !DateUtils.isSameDay(_date, _initialDate);

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _onTextChanged(String _) {
    final original = _original;
    final noteChanged = _noteValue != original?.note;
    final dirty =
        noteChanged ||
        (original == null
            ? _amount.text.isNotEmpty
            : MoneyUtils.tryParseRupees(_amount.text, allowZero: false) !=
                  original.amountPaise);
    if (dirty != _textDirty || noteChanged != _noteDirty) {
      setState(() {
        _textDirty = dirty;
        _noteDirty = noteChanged;
      });
    }
  }

  Future<void> _reload(UserSessionLifecycle lifecycle) async {
    setState(() => _saving = true);
    try {
      final latest = await ref
          .read(financeTransactionRepositoryProvider)
          .getTransferById(_original!.id);
      if (!mounted || lifecycle.isClosing) return;
      if (latest == null) {
        setState(() {
          _missing = true;
          _notice = 'This transfer is no longer available.';
        });
        return;
      }
      ref.invalidate(financeTransactionDependentsProvider(latest.id));
      setState(() {
        _original = latest;
        _from = latest.accountId;
        _to = latest.destinationAccountId;
        _date = latest.transactionDate.toLocal();
        _amount.text = MoneyUtils.toPlainRupees(latest.amountPaise);
        _note.text = latest.note ?? '';
        _textDirty = false;
        _noteDirty = false;
        _stale = false;
        _referenced = false;
        _notice = null;
      });
    } catch (_) {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _notice = 'Unable to reload the transfer.');
      }
    } finally {
      if (mounted && !lifecycle.isClosing) setState(() => _saving = false);
    }
  }

  Future<void> _leave({bool reload = false}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving ||
        _modal ||
        lifecycle.isClosing ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_dirty && !reload) {
      Navigator.of(context).pop();
      return;
    }
    _modal = true;
    try {
      final discard = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialog) => ResponsiveAlertDialog(
          title: Text(reload ? 'Reload transfer?' : 'Discard transfer?'),
          content: const Text('Your unsaved changes will be lost.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(reload ? 'Discard and reload' : 'Discard'),
            ),
          ],
        ),
      );
      if (mounted && !lifecycle.isClosing && discard == true) {
        if (reload) {
          await _reload(lifecycle);
        } else {
          Navigator.of(context).pop();
        }
      }
    } finally {
      _modal = false;
    }
  }

  Future<void> _pickDate() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_modal || _saving || lifecycle.isClosing) return;
    final today = DateUtils.dateOnly(
      ref.read(financeTransactionClockProvider)().toLocal(),
    );
    final first = _earliestTransferDate();
    if (today.isBefore(first)) {
      setState(
        () => _notice = 'No eligible date exists for these accounts yet.',
      );
      return;
    }
    _modal = true;
    try {
      final selected = await showFinanceCompletedDatePicker(
        context: context,
        selected: _date,
        today: today,
        first: first,
      );
      if (mounted && !lifecycle.isClosing && selected != null) {
        setState(
          () => _date = DateUtils.isSameDay(selected, _initialDate)
              ? _initialDate
              : selected,
        );
      }
    } finally {
      _modal = false;
    }
  }

  DateTime _earliestTransferDate() => earliestCompletedDate(
    ref
        .read(financeAccountNotifierProvider)
        .activeAccounts
        .where((account) => account.id == _from || account.id == _to)
        .map((account) => account.openingBalanceDate),
  );

  Future<void> _save({required bool noteOnly}) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_saving || _modal || lifecycle.isClosing || _stale || _missing) return;
    final original = _original;
    if (original != null && (!_dirty || (noteOnly && !_noteDirty))) {
      Navigator.of(context).pop();
      return;
    }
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
      final amount = noteOnly
          ? original!.amountPaise
          : MoneyUtils.parseRupees(_amount.text, allowZero: false);
      final note = _noteValue;
      final draft =
          original ??
          (_draft ??= repository.newTransferDraft(
            fromAccountId: _from!,
            toAccountId: _to!,
            amountPaise: amount,
            transactionDate: _date,
            note: note,
          ));
      final instant =
          original != null &&
              (noteOnly || DateUtils.isSameDay(_date, _initialDate))
          ? original.transactionDate
          : _date;
      final moved =
          !noteOnly &&
          (original == null ||
              original.accountId != _from ||
              original.destinationAccountId != _to);
      final redated =
          original == null ||
          original.transactionDate.millisecondsSinceEpoch !=
              instant.millisecondsSinceEpoch;
      final financialChange =
          moved || redated || amount != original.amountPaise;
      final now = ref.read(financeTransactionClockProvider)();
      if (financialChange &&
          FinanceDateUtils.isAfterLocalToday(instant.toLocal(), now)) {
        setState(() => _notice = 'Choose a transfer date on or before today.');
        return;
      }
      if (moved || redated) {
        final first = _earliestTransferDate();
        if (DateUtils.dateOnly(instant.toLocal()).isBefore(first)) {
          setState(
            () => _notice = DateUtils.dateOnly(now.toLocal()).isBefore(first)
                ? 'No eligible date exists for these accounts yet.'
                : 'Choose a date on or after both opening dates.',
          );
          return;
        }
      }
      final proposed = FinanceTransaction.fromMap({
        ...draft.toMap(),
        'account_id': noteOnly ? original!.accountId : _from,
        'destination_account_id': noteOnly
            ? original!.destinationAccountId
            : _to,
        'amount_paise': amount,
        'transaction_date_ms': instant.millisecondsSinceEpoch,
        'note': note,
      });
      final saved = await (original == null
          ? repository.createTransfer(proposed)
          : repository.updateTransfer(proposed));
      if (mounted && !lifecycle.isClosing) Navigator.of(context).pop(saved);
    } on FinanceTransactionError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      if (error.issue == FinanceTransactionIssue.accountArchived ||
          error.issue == FinanceTransactionIssue.accountMissing) {
        await ref.read(financeAccountNotifierProvider.notifier).refresh();
      }
      if (mounted && !lifecycle.isClosing) {
        setState(() {
          _stale = error.issue == FinanceTransactionIssue.stale;
          _missing = error.issue == FinanceTransactionIssue.missing;
          _referenced =
              _referenced || error.issue == FinanceTransactionIssue.referenced;
          _notice = switch (error.issue) {
            FinanceTransactionIssue.stale =>
              'This transfer changed. Reload it before saving.',
            FinanceTransactionIssue.missing =>
              'This transfer is no longer available.',
            FinanceTransactionIssue.referenced =>
              'This transfer has historical references. You can edit its note.',
            FinanceTransactionIssue.accountMissing ||
            FinanceTransactionIssue.accountArchived =>
              'Choose two accounts that are still active.',
            FinanceTransactionIssue.futureDate =>
              'Choose a transfer date on or before today.',
            FinanceTransactionIssue.beforeOpeningDate =>
              'Choose a date on or after both opening dates.',
            FinanceTransactionIssue.duplicate =>
              'This draft ID belongs to a different saved transfer. Check history.',
            _ => 'Unable to save the transfer. Try again.',
          };
        });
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
    required bool locked,
  }) {
    final eligible = accounts
        .where((account) => account.id != exclude)
        .toList();
    final account = eligible.where((account) => account.id == id).firstOrNull;
    final selected = account?.id;
    return DropdownButtonFormField<String>(
      key: ValueKey((label, selected)),
      initialValue: selected,
      isExpanded: true,
      decoration: financeFieldDecoration(
        context,
        label,
        account?.type.presentation.$2 ??
            (label == 'From' ? Icons.north_east : Icons.south_west),
      ),
      items: [
        for (final account in eligible)
          DropdownMenuItem(
            value: account.id,
            child: Text(account.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: locked ? null : select,
      validator: (value) => value == null ? 'Choose an active account.' : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeAccountNotifierProvider);
    final accounts = state.activeAccounts;
    final from = accounts.where((account) => account.id == _from).firstOrNull;
    final to = accounts.where((account) => account.id == _to).firstOrNull;
    final original = _original;
    final originalFrom = state.accounts
        .where((account) => account.id == original?.accountId)
        .firstOrNull;
    final originalTo = state.accounts
        .where((account) => account.id == original?.destinationAccountId)
        .firstOrNull;
    final archived =
        originalFrom?.isArchived == true || originalTo?.isArchived == true;
    final references = original == null || archived
        ? null
        : ref.watch(financeTransactionDependentsProvider(original.id));
    final noteOnly =
        original != null &&
        (archived || _referenced || references?.asData?.value == true);
    final checking =
        references?.isLoading == true ||
        (original != null && state.isInitialLoading);
    final readFailed = references?.hasError == true;
    final locked = _saving || noteOnly || checking || readFailed;
    return PopScope<FinanceTransaction>(
      canPop: !_dirty && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: FinanceDashboardColors.of(context).page,
        appBar: AppBar(
          title: Text(original == null ? 'Transfer money' : 'Edit transfer'),
          leading: BackButton(onPressed: _leave),
        ),
        body: SafeArea(
          top: false,
          child: Align(
            alignment: Alignment.topCenter,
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
                      FinanceSurface(
                        emphasized: true,
                        child: TextFormField(
                          controller: _amount,
                          enabled: !locked,
                          onChanged: _onTextChanged,
                          style: Theme.of(context).textTheme.headlineSmall,
                          decoration: financeFieldDecoration(
                            context,
                            'Amount (₹)',
                            Icons.currency_rupee,
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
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
                      if (state.isInitialLoading)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Loading accounts',
                        )
                      else if (!noteOnly && accounts.length < 2)
                        const Text(
                          'Two active accounts are required to transfer money.',
                        ),
                      if (noteOnly) ...[
                        Text(
                          'From: ${originalFrom?.name ?? 'Account unavailable'}',
                        ),
                        Text(
                          'To: ${originalTo?.name ?? 'Account unavailable'}',
                        ),
                        const Text(
                          'Only the note can be changed for this transfer.',
                        ),
                      ] else ...[
                        _picker(
                          label: 'From',
                          accounts: accounts,
                          id: _from,
                          exclude: _to,
                          locked: locked,
                          select: (id) => setState(() => _from = id),
                        ),
                        _picker(
                          label: 'To',
                          accounts: accounts,
                          id: _to,
                          exclude: _from,
                          locked: locked,
                          select: (id) => setState(() => _to = id),
                        ),
                        if (from != null && to != null)
                          TextButton.icon(
                            onPressed: locked
                                ? null
                                : () => setState(() {
                                    final source = _from;
                                    _from = _to;
                                    _to = source;
                                  }),
                            icon: const Icon(Icons.swap_horiz),
                            label: const Text('Swap accounts'),
                          ),
                        if (!checking &&
                            !readFailed &&
                            from != null &&
                            to != null)
                          FinanceTransferBalances(
                            fromId: from.id,
                            toId: to.id,
                            amount: _amount,
                            original: original,
                          ),
                      ],
                      OutlinedButton.icon(
                        style: financeOutlineStyle(context),
                        onPressed: locked ? null : _pickDate,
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
                        decoration: financeFieldDecoration(
                          context,
                          'Note (optional)',
                          Icons.notes_outlined,
                        ),
                      ),
                      if (checking)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Checking transfer references',
                        ),
                      if (readFailed)
                        TextButton(
                          onPressed: () => ref.invalidate(
                            financeTransactionDependentsProvider(original!.id),
                          ),
                          child: const Text('Retry checking references'),
                        ),
                      if (_stale && !_missing)
                        TextButton(
                          onPressed: _saving
                              ? null
                              : () => _leave(reload: true),
                          child: const Text('Reload transfer'),
                        ),
                      if (_notice case final notice?)
                        Semantics(liveRegion: true, child: Text(notice)),
                      FilledButton(
                        onPressed:
                            _saving ||
                                _stale ||
                                _missing ||
                                checking ||
                                readFailed ||
                                (noteOnly ? !_noteDirty : accounts.length < 2)
                            ? null
                            : () => _save(noteOnly: noteOnly),
                        child: Text(
                          _saving
                              ? 'Saving…'
                              : noteOnly
                              ? 'Save note only'
                              : 'Save Transfer',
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
}
