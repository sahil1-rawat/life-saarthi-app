import 'package:flutter/material.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_cash_counts_screen.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_cash.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_cash_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_cash_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_cash_screen.dart';

final _now = DateTime(2026, 12, 17, 13);

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  bool get isSessionClosing => false;
  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [
    FinanceAccount(
      id: 'cash',
      name: 'Pocket',
      type: FinanceAccountType.cash,
      openingBalancePaise: 125,
      openingBalanceDate: DateTime.utc(2026),
      createdAt: _now,
      updatedAt: _now,
    ),
  ];
}

class _Cash extends Fake implements FinanceCashRepository {
  final items = <CashDenomination>[];
  final counts = <CashCount>[];
  @override
  Future<List<CashCount>> history(String accountId, {int page = 0}) async =>
      List.of(counts);
  @override
  Future<CashCount> recordCount(
    String accountId,
    DateTime date,
    Map<CashDenomination, int> quantities,
  ) async {
    final count = CashCount(1, date, _now, cashTotal(quantities), 125);
    counts.add(count);
    return count;
  }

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
  testWidgets('cash count saves once and shows exact variance above keyboard', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(340, 680);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cash = _Cash()
      ..items.add(const CashDenomination(1, CashKind.note, 100));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          financeCashRepositoryProvider.overrideWithValue(cash),
          financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
          financeTransactionClockProvider.overrideWithValue(() => _now),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.5),
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 18),
              viewInsets: const EdgeInsets.only(bottom: 160),
            ),
            child: child!,
          ),
          home: const FinanceCashCountsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(DropdownButton<String>));
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pocket').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(TextFormField),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.pumpAndSettle();
    final save = find.text('Save count');
    await tester.scrollUntilVisible(
      save,
      80,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(520));
    await tester.tap(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(cash.counts.single.variance, BigInt.from(175));
    expect(find.textContaining('Count saved. Variance: ₹1.75'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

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
