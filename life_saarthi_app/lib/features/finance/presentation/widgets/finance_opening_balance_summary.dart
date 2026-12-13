import 'package:flutter/material.dart';

import '../../data/models/finance_account.dart';
import '../../utils/money_utils.dart';
import 'finance_dashboard_colors.dart';

class FinanceOpeningBalanceSummary extends StatelessWidget {
  const FinanceOpeningBalanceSummary({
    super.key,
    required this.activeAccounts,
    required this.archivedCount,
  });

  final List<FinanceAccount> activeAccounts;
  final int archivedCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    // Check the final signed total so accounts can offset even large subtotals.
    final total = activeAccounts.fold(
      BigInt.zero,
      (sum, account) => sum + BigInt.from(account.openingBalancePaise),
    );
    final overflow = total.abs() > BigInt.from(MoneyUtils.maxAbsPaise);
    final amount = overflow ? null : MoneyUtils.formatPaise(total.toInt());
    final detailStyle = theme.textTheme.bodySmall?.copyWith(
      color: FinanceDashboardColors.summaryDetail,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.summary,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.12),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Total opening balance', style: detailStyle),
            const SizedBox(height: 4),
            Text(
              amount ?? 'Total unavailable',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: FinanceDashboardColors.summaryText,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (overflow) ...[
              const SizedBox(height: 4),
              Text(
                'The total exceeds the supported amount range.',
                style: detailStyle,
              ),
            ],
            const SizedBox(height: 10),
            Text('Active accounts · All opening dates', style: detailStyle),
            Wrap(
              spacing: 16,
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
