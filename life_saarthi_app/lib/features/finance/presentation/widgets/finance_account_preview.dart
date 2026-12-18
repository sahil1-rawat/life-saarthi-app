import 'package:flutter/material.dart';

import '../../data/models/finance_enums.dart';
import '../../utils/money_utils.dart';
import 'finance_account_type_tile.dart';

class FinanceAccountPreview extends StatelessWidget {
  const FinanceAccountPreview({
    super.key,
    required this.name,
    required this.type,
    required this.balance,
    required this.bankName,
    required this.lastFourDigits,
  });

  final TextEditingController name;
  final FinanceAccountType? type;
  final TextEditingController balance, bankName, lastFourDigits;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const ink = Color(0xFFF1F4FC);
    const detail = Color(0xFFDCE4FA);
    final (typeLabel, typeIcon) =
        type?.presentation ??
        ('No type selected', Icons.account_balance_wallet_outlined);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 130);
    final detailStyle = theme.textTheme.bodySmall?.copyWith(color: detail);

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: theme.brightness == Brightness.dark
                ? const [Color(0xFF192442), Color(0xFF35477F)]
                : const [Color(0xFF263358), Color(0xFF455998)],
          ),
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              top: -74,
              end: -44,
              child: IgnorePointer(
                child: Container(
                  width: 184,
                  height: 184,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: ink.withValues(alpha: 0.09),
                      width: 28,
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              bottom: -78,
              end: 28,
              child: IgnorePointer(
                child: Container(
                  width: 144,
                  height: 144,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ink.withValues(alpha: 0.04),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'LIFE SAARTHI',
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: ink,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(typeLabel, style: detailStyle),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: ink.withValues(alpha: 0.12),
                        foregroundColor: ink,
                        child: AnimatedSwitcher(
                          duration: duration,
                          child: Icon(
                            typeIcon,
                            key: ValueKey(typeIcon),
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Opening balance', style: detailStyle),
                  ListenableBuilder(
                    listenable: balance,
                    builder: (context, _) {
                      final paise = MoneyUtils.tryParseRupees(
                        balance.text,
                        allowNegative: true,
                      );
                      return AnimatedSwitcher(
                        duration: Duration.zero,
                        child: Text(
                          paise == null ? '—' : MoneyUtils.formatPaise(paise),
                          semanticsLabel: paise == null
                              ? 'Opening balance unavailable'
                              : null,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      ListenableBuilder(
                        listenable: name,
                        builder: (context, _) {
                          final name = this.name.text.trim();
                          return Text(
                            name.isEmpty ? 'Your account' : name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: ink,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        },
                      ),
                      ListenableBuilder(
                        listenable: lastFourDigits,
                        builder: (context, _) {
                          final digits = lastFourDigits.text.trim();
                          if (!RegExp(r'^[0-9]{4}$').hasMatch(digits)) {
                            return const SizedBox.shrink();
                          }
                          return Text(
                            '•••• $digits',
                            semanticsLabel: 'Account ending in $digits',
                            style: detailStyle,
                          );
                        },
                      ),
                    ],
                  ),
                  ListenableBuilder(
                    listenable: bankName,
                    builder: (context, _) {
                      final bank = bankName.text.trim();
                      if (bank.isEmpty) return const SizedBox.shrink();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 2),
                          Text(
                            bank,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: detailStyle,
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
