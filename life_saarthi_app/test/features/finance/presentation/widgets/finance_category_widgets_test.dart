import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/constants/default_finance_categories.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_card.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_icons.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_category_summary.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_dashboard_colors.dart';

Future<void> _mount(WidgetTester tester, Widget child) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 340, child: child)),
    ),
  ),
);

Finder get _ring => find.descendant(
  of: find.byType(FinanceCategorySummary),
  matching: find.byType(CustomPaint),
);

void main() {
  testWidgets('all catalog icons have accessible contrast in both themes', (
    tester,
  ) async {
    final keys = DefaultFinanceCategories.all.map(
      (definition) => definition.iconKey,
    );
    expect(FinanceCategoryIcons.byKey.keys, unorderedEquals(keys));
    for (final key in keys) {
      expect(
        FinanceCategoryIcons.forKey(key),
        isNot(same(FinanceCategoryIcons.fallback)),
      );
    }
    for (final key in ['', 'category', 'unsupported']) {
      expect(
        FinanceCategoryIcons.forKey(key),
        same(FinanceCategoryIcons.fallback),
      );
    }

    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: const SizedBox(key: ValueKey('contrast-theme')),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(
        find.byKey(const ValueKey('contrast-theme')),
      );
      expect(Theme.of(context).brightness, brightness);
      final colors = FinanceDashboardColors.of(context);
      for (final icon in [
        ...FinanceCategoryIcons.byKey.values,
        FinanceCategoryIcons.fallback,
      ]) {
        final tint = Color.alphaBlend(
          icon.accent.withValues(alpha: 0.18),
          colors.surface,
        );
        final foreground = icon.foreground(brightness).computeLuminance();
        final background = tint.computeLuminance();
        final contrast =
            (math.max(foreground, background) + 0.05) /
            (math.min(foreground, background) + 0.05);
        expect(
          contrast,
          greaterThanOrEqualTo(3),
          reason: '$brightness ${icon.icon}',
        );
      }
    }
  });

  testWidgets('category cards show the icon fallback and archive status', (
    tester,
  ) async {
    final category = DefaultFinanceCategories.all.first
        .toCategory(timestamp: DateTime.utc(2026))
        .copyWith(iconKey: '', isArchived: true);
    await _mount(
      tester,
      FinanceCategoryCard(
        category: category,
        layout: FinanceCategoryLayout.list,
      ),
    );
    expect(find.byIcon(FinanceCategoryIcons.fallback.icon), findsOneWidget);
    expect(find.text(category.name), findsOneWidget);
    expect(find.text('Default category'), findsOneWidget);
    expect(find.text('Archived category'), findsOneWidget);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets(
    'distribution uses actual proportions and excludes the archive count',
    (tester) async {
      await _mount(
        tester,
        const FinanceCategorySummary(
          activeIncomeCount: 1,
          activeExpenseCount: 3,
          archivedCount: 5,
        ),
      );
      expect(
        _ring,
        paints
          ..arc(
            sweepAngle: math.pi / 2,
            color: FinanceCategorySummary.incomeAccent,
          )
          ..arc(
            sweepAngle: 3 * math.pi / 2,
            color: FinanceCategorySummary.expenseAccent,
          ),
      );
      expect(
        tester.getSemantics(
          find.bySemanticsLabel('Active category distribution'),
        ),
        isSemantics(isImage: true, value: 'Income 1, expenses 3'),
      );
      expect(find.text('4'), findsNWidgets(2));
      expect(find.text('Archived 5'), findsOneWidget);
    },
  );

  for (final (income, expense, color) in [
    (0, 0, null),
    (2, 0, FinanceCategorySummary.incomeAccent),
    (0, 2, FinanceCategorySummary.expenseAccent),
  ]) {
    testWidgets(
      'distribution paints safely for $income income and $expense expense',
      (tester) async {
        await _mount(
          tester,
          FinanceCategorySummary(
            activeIncomeCount: income,
            activeExpenseCount: expense,
            archivedCount: 3,
          ),
        );
        if (color == null) {
          expect(_ring, paintsExactlyCountTimes(#drawArc, 0));
          expect(_ring, paints..circle(style: PaintingStyle.stroke));
        } else {
          expect(_ring, paintsExactlyCountTimes(#drawArc, 1));
          expect(_ring, paints..arc(sweepAngle: 2 * math.pi, color: color));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
