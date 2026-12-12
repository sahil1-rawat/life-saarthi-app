import 'package:flutter/material.dart';

import '../../data/models/finance_category.dart';
import 'finance_category_icons.dart';
import 'finance_dashboard_colors.dart';

enum FinanceCategoryLayout { list, grid }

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
    final details = theme.textTheme.bodySmall?.copyWith(color: colors.detail);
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
              Flexible(child: Text('Archived', style: details)),
            ],
          ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(17),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: layout == FinanceCategoryLayout.grid
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 9,
                children: [
                  if (action == null)
                    tile
                  else
                    Row(children: [tile, const Spacer(), action!]),
                  identity,
                ],
              )
            : Row(
                spacing: 11,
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
