import 'package:flutter/material.dart';

enum FinanceTone { income, expense, neutral }

Color financeToneColor(BuildContext context, FinanceTone tone) {
  final theme = Theme.of(context);
  return switch (tone) {
    FinanceTone.income =>
      theme.brightness == Brightness.dark
          ? const Color(0xFF8CDBC2)
          : const Color(0xFF00634C),
    FinanceTone.expense => theme.colorScheme.error,
    FinanceTone.neutral => theme.colorScheme.onSurface,
  };
}

class FinanceQuickAction extends StatelessWidget {
  const FinanceQuickAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.tone = FinanceTone.neutral,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final FinanceTone tone;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(62, 48),
      foregroundColor: financeToneColor(context, tone),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        FinanceIcon(icon, tone: tone),
        Text(label),
      ],
    ),
  );
}

abstract final class FinanceSpacing {
  static const small = 8.0;
  static const medium = 12.0;
  static const large = 16.0;
}

ButtonStyle financeOutlineStyle(BuildContext context) =>
    OutlinedButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
    );

OutlineInputBorder financeInputBorder(BorderSide side) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(14),
  borderSide: side,
);

InputDecoration financeFieldDecoration(
  BuildContext context,
  String label,
  IconData icon, {
  bool amount = false,
  FinanceTone tone = FinanceTone.neutral,
}) {
  final colors = Theme.of(context).colorScheme;
  final accent = financeToneColor(context, tone);
  return InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, size: amount ? 26 : 20, color: accent),
    floatingLabelStyle: TextStyle(color: accent),
    errorMaxLines: 3,
    filled: true,
    fillColor: colors.surface,
    border: financeInputBorder(BorderSide(color: colors.outlineVariant)),
    enabledBorder: financeInputBorder(BorderSide(color: colors.outlineVariant)),
    focusedBorder: financeInputBorder(BorderSide(color: accent, width: 2)),
  );
}

class FinanceSurface extends StatelessWidget {
  const FinanceSurface({super.key, required this.child, this.compact = false});

  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(FinanceSpacing.large),
      ),
      child: Padding(
        padding: EdgeInsets.all(
          compact ? FinanceSpacing.medium : FinanceSpacing.large,
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: colors.onSurface),
          child: child,
        ),
      ),
    );
  }
}

/// Reserve the sync indicator's width so pending reads never reflow amounts.
class FinanceBalanceLabel extends StatelessWidget {
  const FinanceBalanceLabel(
    this.label, {
    super.key,
    required this.style,
    required this.pending,
    required this.pendingLabel,
  });
  final String label, pendingLabel;
  final TextStyle? style;
  final bool pending;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(child: Text(label, style: style)),
      SizedBox(
        width: 18,
        child: pending
            ? Tooltip(
                message: pendingLabel,
                child: Icon(Icons.sync, size: 16, color: style?.color),
              )
            : null,
      ),
    ],
  );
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
  const FinanceIcon(this.icon, {super.key, this.tone = FinanceTone.neutral});

  final IconData icon;
  final FinanceTone tone;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(FinanceSpacing.medium),
        ),
        child: Padding(
          padding: const EdgeInsets.all(FinanceSpacing.small),
          child: Icon(icon, color: financeToneColor(context, tone), size: 20),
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

class FinanceFormLayout extends StatelessWidget {
  const FinanceFormLayout({
    super.key,
    required this.formKey,
    required this.children,
    required this.action,
    this.message,
  });

  final GlobalKey<FormState> formKey;
  final List<Widget> children;
  final Widget action;
  final String? message;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hasFooter =
                constraints.maxHeight >=
                MediaQuery.textScalerOf(context).scale(16) * 25;
            final submit = Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (message case final error?) FinanceFeedback(message: error),
                action,
              ],
            );
            return Column(
              children: [
                Expanded(
                  child: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 10,
                        children: [...children, if (!hasFooter) submit],
                      ),
                    ),
                  ),
                ),
                if (hasFooter)
                  Material(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: submit,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
