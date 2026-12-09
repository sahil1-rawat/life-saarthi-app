import 'package:flutter/material.dart';

import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import 'finance_dashboard_colors.dart';

Future<bool?> showFinanceAccountArchiveDialog(
  BuildContext context, {
  required FinanceAccount account,
  required bool archive,
}) {
  return showDialog<bool>(
    context: context,
    useRootNavigator: false,
    builder: (context) {
      final theme = Theme.of(context);
      final colors = FinanceDashboardColors.of(context);
      final action = archive ? 'Archive Account' : 'Restore Account';
      return ResponsiveAlertDialog(
        backgroundColor: colors.surface,
        title: Row(
          spacing: 12,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: colors.selected,
              foregroundColor: colors.accent,
              child: Icon(
                archive ? Icons.archive_outlined : Icons.unarchive_outlined,
              ),
            ),
            Expanded(
              child: Text('$action?', style: TextStyle(color: colors.text)),
            ),
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              account.name,
              style: theme.textTheme.titleMedium?.copyWith(color: colors.text),
            ),
            Text(
              archive
                  ? 'This account will move to Archived. Its financial history is preserved. The active opening balance summary will exclude this account.'
                  : 'This account will move to Active. Its financial history is preserved. The active opening balance summary will include this account.',
              style: TextStyle(color: colors.detail),
            ),
          ],
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: colors.accent),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.accent,
              foregroundColor: colors.onAccent,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      );
    },
  );
}
