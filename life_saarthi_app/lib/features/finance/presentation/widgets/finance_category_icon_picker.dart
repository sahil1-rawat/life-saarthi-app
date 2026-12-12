import 'package:flutter/material.dart';

import '../../../../core/widgets/layout/keyboard_inset_scroll_view.dart';
import 'finance_category_icons.dart';
import 'finance_dashboard_colors.dart';

class FinanceCategoryIconPicker extends StatelessWidget {
  const FinanceCategoryIconPicker({super.key, required this.selectedKey});

  final String selectedKey;

  static Future<String?> show(
    BuildContext context, {
    required String selectedKey,
  }) => showModalBottomSheet<String>(
    context: context,
    useRootNavigator: false,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: FinanceDashboardColors.of(context).surface,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: FinanceCategoryIconPicker(selectedKey: selectedKey),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceDashboardColors.of(context);

    Widget choice(String key, FinanceCategoryIcon option) => ChoiceChip(
      label: Text(option.label),
      labelStyle: TextStyle(color: colors.text),
      avatar: Icon(
        option.icon,
        color: option.foreground(theme.brightness),
        size: 20,
      ),
      selected: key == selectedKey,
      selectedColor: colors.selected,
      backgroundColor: colors.page,
      side: BorderSide.none,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onSelected: (_) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          Navigator.of(context).pop(key);
        }
      },
    );

    return KeyboardInsetScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    'Choose an icon',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.text,
                    ),
                  ),
                ),
              ),
              const CloseButton(),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              choice(
                FinanceCategoryIcons.genericKey,
                FinanceCategoryIcons.fallback,
              ),
              for (final option in FinanceCategoryIcons.byKey.entries)
                choice(option.key, option.value),
            ],
          ),
        ],
      ),
    );
  }
}
