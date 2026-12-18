import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/session/user_session_lifecycle.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_cash.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_cash_provider.dart';
import '../providers/finance_transaction_repository_provider.dart';
import '../widgets/finance_completed_date_picker.dart';
import '../widgets/finance_ui.dart';

class FinanceCashCountsScreen extends ConsumerStatefulWidget {
  const FinanceCashCountsScreen({super.key});
  @override
  ConsumerState<FinanceCashCountsScreen> createState() => _CountsState();
}

class _CountsState extends ConsumerState<FinanceCashCountsScreen> {
  String? _account;
  DateTime? _date;
  bool _busy = false;
  int _page = 0;
  int _revision = 0;
  final _amounts = <int, String>{};
  String? _message;
  DateTime get _today =>
      FinanceDateUtils.localDate(ref.read(financeTransactionClockProvider)());
  void _reset() {
    _revision++;
    _page = 0;
    _amounts.clear();
    _message = null;
  }

  Map<CashDenomination, int> _entries(List<CashDenomination> items) {
    final result = <CashDenomination, int>{};
    for (final item in items) {
      final text = _amounts[item.id]?.trim() ?? '';
      if (text.isEmpty) continue;
      if (!RegExp(r'^[0-9]{1,16}$').hasMatch(text)) {
        throw const FormatException('Use whole, non-negative quantities.');
      }
      result[item] = int.parse(text);
    }
    return result;
  }

  Future<void> _chooseDate(FinanceAccount account) async {
    if (_busy) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return;
    setState(() => _busy = true);
    try {
      final day = await showFinanceCompletedDatePicker(
        context: context,
        selected: _date ?? _today,
        today: FinanceDateUtils.localMidnight(_today),
        first: FinanceDateUtils.localMidnight(account.openingBalanceDate),
      );
      if (day != null && mounted && !lifecycle.isClosing) {
        setState(() => _date = FinanceDateUtils.dateOnly(day));
      }
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _save(
    FinanceAccount account,
    List<CashDenomination> items,
    DateTime day,
  ) async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_busy || lifecycle.isClosing || _amounts.isEmpty) return;
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(financeCashRepositoryProvider)
          .recordCount(account.id, day, _entries(items));
      if (!mounted || lifecycle.isClosing) return;
      _reset();
      ref.invalidate(cashHistoryProvider);
      _message =
          'Count saved. Variance: ${MoneyUtils.formatAggregatePaise(result.variance)}';
    } on FormatException catch (error) {
      _message = error.message;
    } catch (_) {
      _message =
          'Could not save the count. Check the account, date and denominations.';
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(financeAccountNotifierProvider);
    final accounts = state.accounts
        .where((a) => a.type == FinanceAccountType.cash)
        .toList();
    final account = accounts.where((a) => a.id == _account).firstOrNull;
    final rows = ref.watch(cashDenominationsProvider);
    final items = rows.value ?? const <CashDenomination>[];
    final day = _date ?? _today;
    final format = MaterialLocalizations.of(context);
    String total;
    try {
      total = MoneyUtils.formatPaise(cashTotal(_entries(items)));
    } on FormatException catch (error) {
      total = error.message;
    }
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Cash counts')),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Compare physical cash with the ledger through the selected day. Saving never changes your balance.',
                  ),
                  if (state.isInitialLoading)
                    const LinearProgressIndicator()
                  else if (state.loadFailure !=
                          FinanceAccountLoadFailure.none &&
                      accounts.isEmpty)
                    FinanceFeedback(
                      message: 'Could not load accounts.',
                      actionLabel: 'Retry',
                      onAction: () => ref
                          .read(financeAccountNotifierProvider.notifier)
                          .refresh(),
                    )
                  else if (accounts.isEmpty)
                    const Text(
                      'Add a cash account in Finance to record a count.',
                    )
                  else
                    DropdownButton<String>(
                      isExpanded: true,
                      value: account?.id,
                      hint: const Text('Choose cash account'),
                      itemHeight: null,
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              a.isArchived ? '${a.name} (archived)' : a.name,
                            ),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (id) {
                              if (id != _account) {
                                setState(() {
                                  _reset();
                                  _account = id;
                                  _date = null;
                                });
                              }
                            },
                    ),
                  if (account != null) ...[
                    if (account.isArchived)
                      const Text('Archived account · History only')
                    else if (account.openingBalanceDate.isAfter(_today))
                      const Text('This account has not opened yet.')
                    else ...[
                      OutlinedButton(
                        onPressed: _busy ? null : () => _chooseDate(account),
                        child: Text(
                          'Count date · ${format.formatShortDate(day)}',
                        ),
                      ),
                      if (rows.hasError)
                        FinanceFeedback(
                          message: 'Could not load denominations.',
                          actionLabel: 'Retry',
                          onAction: () =>
                              ref.invalidate(cashDenominationsProvider),
                        )
                      else if (rows.isLoading)
                        const LinearProgressIndicator()
                      else if (items.isEmpty)
                        const Text('Add denominations in Cash tracker first.')
                      else ...[
                        const Text(
                          'Leave unused values blank. Enter 0 explicitly for an empty count.',
                        ),
                        for (final item in items)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: TextFormField(
                              key: ValueKey('$_revision-${item.id}'),
                              initialValue: _amounts[item.id],
                              enabled: !_busy,
                              decoration: financeFieldDecoration(
                                context,
                                item.label,
                                Icons.numbers,
                              ),
                              keyboardType: TextInputType.number,
                              onChanged: (value) => setState(() {
                                _message = null;
                                _amounts[item.id] = value;
                              }),
                            ),
                          ),
                        Text(
                          'Counted · $total',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        FilledButton(
                          onPressed: _busy || _amounts.isEmpty
                              ? null
                              : () => _save(account, items, day),
                          child: const Text('Save count'),
                        ),
                        if (_message case final message?)
                          Semantics(liveRegion: true, child: Text(message)),
                      ],
                    ],
                    const Divider(),
                    Text(
                      'Count history',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    _History(
                      account.id,
                      _page,
                      (value) => setState(() => _page = value),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _History extends ConsumerWidget {
  const _History(this.account, this.page, this.changePage);
  final String account;
  final int page;
  final ValueChanged<int> changePage;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = cashHistoryProvider((account: account, page: page));
    final format = MaterialLocalizations.of(context);
    return ref
        .watch(provider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => FinanceFeedback(
            message: 'Unable to load count history.',
            actionLabel: 'Retry history',
            onAction: () => ref.invalidate(provider),
          ),
          data: (counts) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (counts.isEmpty) const Text('No cash counts yet.'),
              for (final count in counts.take(20))
                ExpansionTile(
                  key: ValueKey(count.id),
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '${format.formatShortDate(count.day)} · ${MoneyUtils.formatPaise(count.counted)}',
                  ),
                  subtitle: Text(
                    'Ledger snapshot · ${MoneyUtils.formatPaise(count.ledger)}\nVariance · ${MoneyUtils.formatAggregatePaise(count.variance)}',
                  ),
                  children: [
                    Text(
                      'Recorded ${format.formatShortDate(count.recordedAt.toLocal())} ${format.formatTimeOfDay(TimeOfDay.fromDateTime(count.recordedAt.toLocal()))}',
                    ),
                    _Lines(count.id),
                  ],
                ),
              Wrap(
                children: [
                  if (page > 0)
                    TextButton(
                      onPressed: () => changePage(page - 1),
                      child: const Text('Newer counts'),
                    ),
                  if (counts.length > 20)
                    TextButton(
                      onPressed: () => changePage(page + 1),
                      child: const Text('Older counts'),
                    ),
                ],
              ),
            ],
          ),
        );
  }
}

class _Lines extends ConsumerWidget {
  const _Lines(this.id);
  final int id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = cashLinesProvider(id);
    return ref
        .watch(provider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (_, _) => FinanceFeedback(
            message: 'Unable to load count details.',
            actionLabel: 'Retry',
            onAction: () => ref.invalidate(provider),
          ),
          data: (lines) => Column(
            children: [
              if (lines.isEmpty) const Text('Zero cash'),
              for (final line in lines)
                Text(
                  '${line.kind.name} · ${MoneyUtils.formatPaise(line.value)} × ${line.quantity}',
                ),
            ],
          ),
        );
  }
}
