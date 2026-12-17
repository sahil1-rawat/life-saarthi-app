import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_cash.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_cash_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_cash_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_cash_screen.dart';

class _Cash extends Fake implements FinanceCashRepository {
  final items = <CashDenomination>[];
  @override
  Future<List<CashDenomination>> denominations() async => List.of(items);
  @override
  Future<void> save(
    CashKind kind,
    int valuePaise, {
    CashDenomination? original,
  }) async {
    items.add(CashDenomination(1, kind, valuePaise));
  }
}

void main() {
  testWidgets(
    'denominations reject invalid values and save one coin above keyboard at 2x',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 620);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cash = _Cash();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [financeCashRepositoryProvider.overrideWithValue(cash)],
          child: MaterialApp(
            theme: ThemeData.dark(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                padding: const EdgeInsets.fromLTRB(8, 24, 8, 16),
                viewInsets: const EdgeInsets.only(bottom: 180),
              ),
              child: child!,
            ),
            home: const FinanceCashScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(String label) async {
        final target = find.text(label);
        if (target.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            target,
            100,
            scrollable: find.byType(Scrollable).first,
          );
        }
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        expect(tester.getBottomRight(target).dy, lessThanOrEqualTo(440));
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap('Coin');
      await tap('Add denomination');
      expect(cash.items, isEmpty);
      await tester.enterText(find.byType(TextField), '1.25');
      await tester.pumpAndSettle();
      await tap('Add denomination');
      expect(cash.items.single.kind, CashKind.coin);
      expect(cash.items.single.valuePaise, 125);
      expect(tester.takeException(), isNull);
    },
  );
}
