import 'package:flutter/material.dart';

import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import 'finance_dashboard_colors.dart';

Future<bool?> showFinanceCategoryArchiveDialog(
  BuildContext context, {
  required String name,
  required bool archive,
}) => showDialog<bool>(
  context: context,
  useRootNavigator: false,
  builder: (context) {
    final colors = FinanceDashboardColors.of(context);
    final action = archive ? 'Archive category' : 'Restore category';

    void close(bool confirmed) {
      if (context.mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(confirmed);
      }
    }

    return ResponsiveAlertDialog(
      backgroundColor: colors.surface,
      title: Text('$action?', style: TextStyle(color: colors.text)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            name,
            style: TextStyle(color: colors.text, fontWeight: FontWeight.w700),
          ),
          Text(
            archive
                ? 'This category will move to Archived and become unavailable for new transactions. Existing transactions are preserved.'
                : 'This category will move to Active and become available for new transactions.',
            style: TextStyle(color: colors.detail),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => close(false), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => close(true),
          style: FilledButton.styleFrom(
            backgroundColor: colors.accent,
            foregroundColor: colors.onAccent,
          ),
          child: Text(action),
        ),
      ],
    );
  },
);
