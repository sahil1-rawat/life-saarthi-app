import 'package:flutter/material.dart';

abstract final class FinanceSpacing {
  static const small = 8.0;
  static const medium = 12.0;
  static const large = 16.0;
}

ButtonStyle financeOutlineStyle(BuildContext context) =>
    OutlinedButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
    );

InputDecoration financeFieldDecoration(
  BuildContext context,
  String label,
  IconData icon,
) {
  final colors = Theme.of(context).colorScheme;
  return InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, size: 20),
    filled: true,
    fillColor: colors.surfaceContainerLow,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(FinanceSpacing.medium),
    ),
  );
}

class FinanceSurface extends StatelessWidget {
  const FinanceSurface({
    super.key,
    required this.child,
    this.emphasized = false,
  });

  final Widget child;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: emphasized
            ? colors.secondaryContainer
            : colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(FinanceSpacing.large),
      ),
      child: Padding(
        padding: const EdgeInsets.all(FinanceSpacing.large),
        child: DefaultTextStyle.merge(
          style: TextStyle(
            color: emphasized ? colors.onSecondaryContainer : colors.onSurface,
          ),
          child: child,
        ),
      ),
    );
  }
}

class FinanceAmount extends StatelessWidget {
  const FinanceAmount(this.amount, {super.key, this.prominent = false});

  final String amount;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final style = prominent ? theme.headlineSmall : theme.titleMedium;
    return Text(
      amount,
      softWrap: true,
      style: style?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class FinanceIcon extends StatelessWidget {
  const FinanceIcon(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(FinanceSpacing.medium),
        ),
        child: Padding(
          padding: const EdgeInsets.all(FinanceSpacing.small),
          child: Icon(icon, color: colors.onSecondaryContainer, size: 20),
        ),
      ),
    );
  }
}

class FinanceFeedback extends StatelessWidget {
  const FinanceFeedback({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
  }) : assert((actionLabel == null) == (onAction == null));

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: FinanceSpacing.small,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Semantics(liveRegion: true, child: Text(message)),
      if (actionLabel case final label?)
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.onSurface,
          ),
          child: Text(label),
        ),
    ],
  );
}
