import 'package:flutter/material.dart';

import '../../data/models/finance_enums.dart';
import 'finance_account_form_colors.dart';

extension FinanceAccountTypePresentation on FinanceAccountType {
  (String, IconData) get presentation => switch (this) {
    FinanceAccountType.savings => ('Savings', Icons.savings_outlined),
    FinanceAccountType.current => ('Current', Icons.account_balance_outlined),
    FinanceAccountType.cash => ('Cash', Icons.payments_outlined),
    FinanceAccountType.wallet => (
      'Wallet',
      Icons.account_balance_wallet_outlined,
    ),
    FinanceAccountType.other => ('Other', Icons.credit_card_outlined),
  };
}

class FinanceAccountTypeTile extends StatelessWidget {
  const FinanceAccountTypeTile({
    super.key,
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final FinanceAccountType type;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    final (label, icon) = type.presentation;
    final foreground = onTap == null ? colors.detail : colors.text;
    final radius = BorderRadius.circular(16);

    return Semantics(
      label: label,
      button: true,
      selected: selected,
      enabled: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: radius,
          color: selected ? colors.selected : colors.surface,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Icon(
                        icon,
                        color: selected ? colors.accent : foreground,
                        size: 21,
                      ),
                      if (selected)
                        Icon(
                          Icons.check_circle_rounded,
                          color: colors.accent,
                          size: 14,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
