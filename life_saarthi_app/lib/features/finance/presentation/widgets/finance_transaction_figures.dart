import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_account.dart';
import '../../data/repositories/finance_transaction_repository.dart';
import '../../data/models/finance_enums.dart';
import '../../data/models/finance_transaction_error.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_transaction_history_provider.dart';
import '../providers/finance_transaction_figures_provider.dart';
import 'finance_ui.dart';

class FinanceTransactionFigures extends ConsumerStatefulWidget {
  const FinanceTransactionFigures({
    super.key,
    required this.filters,
    this.account,
  });

  final FinanceTransactionHistoryFilters filters;
  final FinanceAccount? account;

  @override
  ConsumerState<FinanceTransactionFigures> createState() => _FiguresState();
}

class _FiguresState extends ConsumerState<FinanceTransactionFigures> {
  FinanceTransactionTotals? _last;
  String _caption = "";
  @override
  Widget build(BuildContext context) {
    final filters = widget.filters;
    final account = widget.account;
    final summaryProvider = financeTransactionSummaryProvider(filters);
    final current = filters.type == FinanceTransactionType.transfer
        ? null
        : ref.watch(summaryProvider);
    if (current == null || current.hasValue) _last = current?.value;
    final pending = current?.isLoading == true && _last != null;
    final totals = pending ? AsyncData(_last!) : current;
    if (!pending) {
      _caption = [
        filters.accountId == null
            ? 'All accounts'
            : account?.name ?? 'Selected account',
        filters.fromInclusive == null ? 'All dates' : 'Selected dates',
        'Income and expenses',
      ].join(' · ');
    }
    final selected = account;
    final balanceProvider = selected == null
        ? null
        : financeCurrentBalanceProvider(selected.id);
    final balance = balanceProvider == null ? null : ref.watch(balanceProvider);
    final style = Theme.of(context).textTheme.titleSmall;

    if (totals == null && balance == null) return const SizedBox.shrink();
    return FinanceSurface(
      compact: true,
      child: Column(
        spacing: 4,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selected != null && balance != null) ...[
            FinanceBalanceLabel(
              'Current balance',
              style: style,
              pending: balance.isLoading && balance.hasValue,
              pendingLabel: 'Updating balance. Showing previous value.',
            ),
            balance.when(
              skipLoadingOnReload: true,
              data: (paise) =>
                  FinanceAmount(MoneyUtils.formatPaise(paise), prominent: true),
              loading: () => const LinearProgressIndicator(
                semanticsLabel: 'Loading current balance',
              ),
              error: (error, _) => FinanceFeedback(
                message: switch (error) {
                  FinanceTransactionError(
                    issue: FinanceTransactionIssue.balanceOutOfRange,
                  ) =>
                    'Current balance is outside the supported range.',
                  FinanceTransactionError(
                    issue: FinanceTransactionIssue.balanceUnavailable,
                  ) =>
                    'Current balance unavailable for this account.',
                  _ => 'Unable to load current balance.',
                },
                onAction: () =>
                    ref.invalidate(financeCurrentBalanceProvider(selected.id)),
                actionLabel: 'Retry balance',
              ),
            ),
            Text(
              'Opening balance · ${MoneyUtils.formatPaise(selected.openingBalancePaise)}',
            ),
            if (totals != null) const Divider(),
          ],
          if (totals != null) ...[
            Semantics(
              liveRegion: pending,
              child: Text(
                pending ? 'Previous totals' : 'Filtered totals',
                style: style,
              ),
            ),
            Text(_caption, style: Theme.of(context).textTheme.bodySmall),
            totals.when(
              data: (summary) => Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [
                  Text(
                    'Income · ${_total(summary.incomePaise)}',
                    style: style?.copyWith(
                      color: financeToneColor(context, FinanceTone.income),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Expense · ${_total(summary.expensePaise)}',
                    style: style?.copyWith(
                      color: financeToneColor(context, FinanceTone.expense),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              loading: () => const LinearProgressIndicator(
                semanticsLabel: 'Loading filtered totals',
              ),
              error: (_, _) => FinanceFeedback(
                message: 'Unable to load filtered totals.',
                onAction: () => ref.invalidate(summaryProvider),
                actionLabel: 'Retry totals',
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _total(int? paise) =>
      paise == null ? 'Outside supported range' : MoneyUtils.formatPaise(paise);
}
