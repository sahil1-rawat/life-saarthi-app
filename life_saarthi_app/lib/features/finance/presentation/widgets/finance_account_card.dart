import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/date_time_utils.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_enums.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_transaction_figures_provider.dart';
import 'finance_account_type_tile.dart';
import 'finance_dashboard_colors.dart';
import 'finance_ui.dart';

enum FinanceAccountLayout { list, grid, carousel }

enum FinanceAccountAction {
  edit('Edit account', Icons.edit_outlined),
  archive('Archive account', Icons.archive_outlined),
  restore('Restore account', Icons.unarchive_outlined);

  const FinanceAccountAction(this.label, this.icon);

  final String label;
  final IconData icon;
}

class FinanceAccountCard extends ConsumerWidget {
  const FinanceAccountCard({
    super.key,
    required this.account,
    this.layout = FinanceAccountLayout.list,
    this.onAction,
    this.onHistory,
    this.actionsEnabled = true,
  });

  final FinanceAccount account;
  final FinanceAccountLayout layout;
  final ValueChanged<FinanceAccountAction>? onAction;
  final VoidCallback? onHistory;
  final bool actionsEnabled;

  Widget _buildActionMenu(BuildContext context, FinanceDashboardColors colors) {
    final actions = account.isArchived
        ? const [FinanceAccountAction.restore]
        : const [FinanceAccountAction.edit, FinanceAccountAction.archive];
    return PopupMenuButton<FinanceAccountAction>(
      tooltip: 'Actions for ${account.name}',
      enabled: actionsEnabled,
      onSelected: onAction,
      icon: const Icon(Icons.more_horiz_rounded),
      iconSize: 20,
      style: IconButton.styleFrom(
        foregroundColor: colors.accent,
        disabledForegroundColor: colors.detail,
      ),
      color: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      offset: const Offset(0, 4),
      position: PopupMenuPosition.under,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      constraints: const BoxConstraints(minWidth: 164, maxWidth: 248),
      itemBuilder: (context) => [
        for (final action in actions)
          PopupMenuItem(
            value: action,
            child: Row(
              spacing: 12,
              children: [
                Icon(action.icon, size: 20, color: colors.accent),
                Expanded(
                  child: Text(
                    action.label,
                    style: TextStyle(color: colors.text),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    final (typeLabel, typeIcon) = account.type.presentation;
    final accent = switch (account.type) {
      FinanceAccountType.savings => colors.accent,
      FinanceAccountType.current => Color.lerp(
        theme.colorScheme.secondary,
        colors.accent,
        0.50,
      )!,
      FinanceAccountType.cash => Color.lerp(colors.accent, colors.text, 0.30)!,
      FinanceAccountType.wallet => Color.lerp(
        colors.accent,
        colors.detail,
        0.58,
      )!,
      FinanceAccountType.other => colors.detail,
    };
    final bank = account.bankName?.trim();
    final digits = account.lastFourDigits;
    final date = DateTimeUtils.formatDate(account.openingBalanceDate);
    final detailsStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.detail,
    );
    final balanceProvider = financeCurrentBalanceProvider(account.id);
    final currentBalance = ref.watch(balanceProvider);

    final badge = CircleAvatar(
      radius: 20,
      backgroundColor: accent.withValues(alpha: 0.16),
      foregroundColor: accent,
      child: Icon(typeIcon, size: 20),
    );
    final actionMenu = onAction == null
        ? null
        : _buildActionMenu(context, colors);
    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          account.name,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.text,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(typeLabel, style: detailsStyle),
      ],
    );
    final name = onHistory == null
        ? labels
        : Tooltip(
            message: 'Transaction history for ${account.name}',
            child: InkWell(onTap: onHistory, child: labels),
          );
    final identity = layout == FinanceAccountLayout.grid
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (actionMenu == null)
                badge
              else
                Row(children: [badge, const Spacer(), actionMenu]),
              const SizedBox(height: 8),
              name,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              badge,
              const SizedBox(width: 10),
              Expanded(child: name),
            ],
          );

    return Card(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final horizontal =
                layout != FinanceAccountLayout.grid &&
                constraints.maxWidth >= (actionMenu == null ? 248 : 296) &&
                MediaQuery.textScalerOf(context).scale(16) <= 20;
            final balance = Column(
              crossAxisAlignment: horizontal
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                FinanceBalanceLabel(
                  'Current balance',
                  style: detailsStyle,
                  pending: currentBalance.isLoading && currentBalance.hasValue,
                  pendingLabel: 'Updating balance. Showing previous value.',
                ),
                currentBalance.when(
                  skipLoadingOnReload: true,
                  data: (paise) => FinanceAmount(MoneyUtils.formatPaise(paise)),
                  loading: () => const LinearProgressIndicator(
                    semanticsLabel: 'Loading current balance',
                  ),
                  error: (_, _) => FinanceFeedback(
                    message: 'Balance unavailable',
                    onAction: () => ref.invalidate(balanceProvider),
                    actionLabel: 'Retry balance',
                  ),
                ),
                const SizedBox(height: FinanceSpacing.small),
                Text(
                  'Opening balance',
                  style: detailsStyle,
                  textAlign: horizontal ? TextAlign.end : TextAlign.start,
                ),
                Text(
                  MoneyUtils.formatPaise(account.openingBalancePaise),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.detail,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  textAlign: horizontal ? TextAlign.end : TextAlign.start,
                ),
                Text(
                  date,
                  semanticsLabel: 'Opening balance date: $date',
                  style: detailsStyle,
                ),
              ],
            );

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (horizontal)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 5, child: identity),
                      const SizedBox(width: 12),
                      Expanded(flex: 4, child: balance),
                      ?actionMenu,
                    ],
                  )
                else ...[
                  if (layout != FinanceAccountLayout.grid && actionMenu != null)
                    Row(
                      children: [
                        Expanded(child: identity),
                        actionMenu,
                      ],
                    )
                  else
                    identity,
                  const SizedBox(height: 10),
                  balance,
                ],
                if ((bank != null && bank.isNotEmpty) ||
                    digits != null ||
                    account.isArchived) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (bank != null && bank.isNotEmpty)
                        Text(bank, style: detailsStyle),
                      if (digits != null)
                        Text(
                          '•••• $digits',
                          semanticsLabel: 'Account ending in $digits',
                          style: detailsStyle,
                        ),
                      if (account.isArchived)
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: colors.selected,
                            shape: const StadiumBorder(),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              'Archived account',
                              style: detailsStyle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
