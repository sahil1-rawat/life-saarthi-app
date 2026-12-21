import 'package:flutter/material.dart';

import '../../data/models/finance_category.dart';
import '../../data/models/finance_enums.dart';
import 'finance_ui.dart';
import 'finance_category_icons.dart';
import 'finance_dashboard_colors.dart';

enum FinanceCategoryLayout { list, grid }

enum FinanceCategoryAction {
  edit('Edit category', Icons.edit_outlined),
  archive('Archive category', Icons.archive_outlined),
  restore('Restore category', Icons.unarchive_outlined);

  const FinanceCategoryAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

class FinanceCategoryActionMenu extends StatelessWidget {
  const FinanceCategoryActionMenu({
    super.key,
    required this.categoryName,
    required this.actions,
    required this.enabled,
    required this.onSelected,
  });

  final String categoryName;
  final List<FinanceCategoryAction> actions;
  final bool enabled;
  final ValueChanged<FinanceCategoryAction> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceDashboardColors.of(context);
    return PopupMenuButton<FinanceCategoryAction>(
      tooltip: 'Actions for $categoryName',
      icon: const Icon(Icons.more_horiz_rounded),
      color: colors.surface,
      enabled: enabled,
      onSelected: onSelected,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      itemBuilder: (_) => [
        for (final action in actions)
          PopupMenuItem(
            value: action,
            child: Row(
              spacing: 10,
              children: [
                Icon(action.icon, color: colors.accent, size: 20),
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
}

class FinanceCategoryCard extends StatelessWidget {
  const FinanceCategoryCard({
    super.key,
    required this.category,
    required this.layout,
    this.action,
  });

  final FinanceCategory category;
  final FinanceCategoryLayout layout;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);
    final icon = FinanceCategoryIcons.forKey(category.iconKey);
    final tone = category.type == FinanceCategoryType.income
        ? FinanceTone.income
        : FinanceTone.expense;
    final ink = category.isArchived
        ? colors.detail
        : financeToneColor(context, tone);
    final details = theme.textTheme.bodySmall?.copyWith(
      color: ink,
      fontWeight: FontWeight.w600,
    );
    final tile = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: icon.accent.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon.icon,
        size: 21,
        color: icon.foreground(theme.brightness),
      ),
    );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        Text(
          category.name,
          style: theme.textTheme.titleSmall?.copyWith(
            color: colors.text,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          category.isSystem ? 'Default category' : 'Custom category',
          style: details,
        ),
        if (category.isArchived)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              Icon(Icons.archive_outlined, size: 14, color: colors.detail),
              Flexible(child: Text('Archived category', style: details)),
            ],
          ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(FinanceSpacing.large),
        border: Border.all(color: ink.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: layout == FinanceCategoryLayout.grid
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  if (action == null)
                    tile
                  else
                    Row(children: [tile, const Spacer(), action!]),
                  identity,
                ],
              )
            : Row(
                spacing: 8,
                children: [
                  tile,
                  Expanded(child: identity),
                  ?action,
                ],
              ),
      ),
    );
  }
}
