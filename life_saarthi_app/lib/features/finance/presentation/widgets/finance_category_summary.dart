import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'finance_dashboard_colors.dart';

class FinanceCategorySummary extends StatelessWidget {
  const FinanceCategorySummary({
    super.key,
    required this.activeIncomeCount,
    required this.activeExpenseCount,
    required this.archivedCount,
  });

  final int activeIncomeCount;
  final int activeExpenseCount;
  final int archivedCount;

  static const incomeAccent = Color(0xFF77D6AA);
  static const expenseAccent = Color(0xFFA7B5F4);

  @override
  Widget build(BuildContext context) {
    final colors = FinanceDashboardColors.of(context);
    final typography = Theme.of(context).textTheme;
    final activeCount = activeIncomeCount + activeExpenseCount;
    const detailColor = FinanceDashboardColors.summaryDetail;
    const textColor = FinanceDashboardColors.summaryText;
    final labelStyle = typography.labelLarge?.copyWith(color: detailColor);

    Widget metric(String label, int count, Color color) => Text.rich(
      TextSpan(
        text: '$label ',
        children: [
          TextSpan(
            text: '$count',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ),
      style: typography.labelMedium?.copyWith(color: color),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.summary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context);
            final showRing =
                constraints.maxWidth >= 224 && scale.scale(16) <= 23;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Active categories', style: labelStyle),
                          Text(
                            '$activeCount',
                            style: typography.displaySmall?.copyWith(
                              color: textColor,
                              height: 1.12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (showRing) ...[
                      const SizedBox(width: 12),
                      Semantics(
                        image: true,
                        label: 'Active category distribution',
                        value:
                            'Income $activeIncomeCount, expenses $activeExpenseCount',
                        excludeSemantics: true,
                        child: CustomPaint(
                          painter: _CategoryDistributionPainter(
                            incomeFraction: activeCount == 0
                                ? 0
                                : activeIncomeCount / activeCount,
                            hasActiveCategories: activeCount > 0,
                          ),
                          child: SizedBox.square(
                            dimension: 70,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(9),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '$activeCount',
                                    style: typography.titleMedium?.copyWith(
                                      color: textColor,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                Wrap(
                  spacing: 16,
                  runSpacing: 6,
                  children: [
                    metric('Income', activeIncomeCount, incomeAccent),
                    metric('Expenses', activeExpenseCount, expenseAccent),
                    metric('Archived', archivedCount, detailColor),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CategoryDistributionPainter extends CustomPainter {
  const _CategoryDistributionPainter({
    required this.incomeFraction,
    required this.hasActiveCategories,
  });

  final double incomeFraction;
  final bool hasActiveCategories;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 7.0;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - stroke) / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    Paint ringPaint(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color;
    if (!hasActiveCategories) {
      canvas.drawCircle(center, radius, ringPaint(const Color(0xFF46547B)));
      return;
    }

    const start = -math.pi / 2;
    const fullCircle = 2 * math.pi;
    final incomeSweep = fullCircle * incomeFraction;
    if (incomeFraction > 0) {
      canvas.drawArc(
        bounds,
        start,
        incomeSweep,
        false,
        ringPaint(FinanceCategorySummary.incomeAccent),
      );
    }
    if (incomeFraction < 1) {
      canvas.drawArc(
        bounds,
        start + incomeSweep,
        fullCircle - incomeSweep,
        false,
        ringPaint(FinanceCategorySummary.expenseAccent),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CategoryDistributionPainter oldDelegate) =>
      incomeFraction != oldDelegate.incomeFraction ||
      hasActiveCategories != oldDelegate.hasActiveCategories;
}
