import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_account.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_transaction_figures_provider.dart';
import 'finance_dashboard_colors.dart';
import 'finance_ui.dart';

class FinanceOpeningBalanceSummary extends ConsumerStatefulWidget {
  const FinanceOpeningBalanceSummary({
    super.key,
    required this.activeAccounts,
    required this.archivedCount,
  });

  final List<FinanceAccount> activeAccounts;
  final int archivedCount;

  @override
  ConsumerState<FinanceOpeningBalanceSummary> createState() =>
      _FinanceOpeningBalanceSummaryState();
}

class _FinanceOpeningBalanceSummaryState
    extends ConsumerState<FinanceOpeningBalanceSummary> {
  Set<String> _balanceScope = {};
  BigInt? _lastCompleteBalance;

  @override
  Widget build(BuildContext context) {
    final activeAccounts = widget.activeAccounts;
    final archivedCount = widget.archivedCount;
    final scope = {for (final account in activeAccounts) account.id};
    if (scope.length != _balanceScope.length ||
        !scope.every(_balanceScope.contains)) {
      _balanceScope = scope;
      _lastCompleteBalance = null;
    }
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    // Check the final signed total so accounts can offset even large subtotals.
    final total = activeAccounts.fold(
      BigInt.zero,
      (sum, account) => sum + BigInt.from(account.openingBalancePaise),
    );
    final overflow = total.abs() > BigInt.from(MoneyUtils.maxAbsPaise);
    final amount = overflow ? null : MoneyUtils.formatPaise(total.toInt());
    var current = BigInt.zero;
    var loading = false;
    var refreshing = false;
    final failed = <String>[];
    for (final account in activeAccounts) {
      final balance = ref.watch(financeCurrentBalanceProvider(account.id));
      refreshing |= balance.isLoading;
      if (balance.hasError && !balance.isLoading) {
        failed.add(account.id);
      } else if (balance.value case final paise?) {
        current += BigInt.from(paise);
      } else {
        loading = true;
      }
    }
    if (failed.isNotEmpty) {
      _lastCompleteBalance = null;
    } else if (!refreshing) {
      _lastCompleteBalance = current;
    } else if (_lastCompleteBalance case final previous?) {
      current = previous;
      loading = false;
    } else {
      loading = true;
    }
    final currentOverflow = current.abs() > BigInt.from(MoneyUtils.maxAbsPaise);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: FinanceDashboardColors.summaryDetail,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.summary,
            Color.lerp(colors.summary, colors.accent, 0.28)!,
          ],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Total current balance',
                      style: detailStyle?.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                if (failed.isNotEmpty)
                  IconButton(
                    tooltip: 'Retry current total',
                    color: FinanceDashboardColors.summaryText,
                    onPressed: () {
                      for (final id in failed) {
                        ref.invalidate(financeCurrentBalanceProvider(id));
                      }
                    },
                    icon: const Icon(Icons.refresh, size: 19),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              switch ((failed.isNotEmpty, loading, currentOverflow)) {
                (true, _, _) => 'Current total unavailable',
                (_, true, _) => 'Calculating balances…',
                (_, _, true) => 'Current total outside supported range',
                _ => MoneyUtils.formatPaise(current.toInt()),
              },
              key: const ValueKey('finance-current-total'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: FinanceDashboardColors.summaryText,
                fontWeight: FontWeight.w800,
              ),
            ),
            FinanceBalanceLabel(
              'Active accounts · All recorded activity',
              style: detailStyle,
              pending: refreshing && !loading && failed.isEmpty,
              pendingLabel: 'Updating balances. Showing previous total.',
            ),
            Divider(
              height: 8,
              color: FinanceDashboardColors.summaryDetail.withValues(
                alpha: 0.28,
              ),
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Total opening balance', style: detailStyle),
                Text(
                  amount ?? 'Total unavailable',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: FinanceDashboardColors.summaryText,
                  ),
                ),
              ],
            ),
            if (overflow) ...[
              const SizedBox(height: 4),
              Text(
                'The total exceeds the supported amount range.',
                style: detailStyle,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                Text(
                  'Active accounts: ${activeAccounts.length}',
                  style: detailStyle,
                ),
                Text('Archived accounts: $archivedCount', style: detailStyle),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
