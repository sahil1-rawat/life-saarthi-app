import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_cash.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_cash_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_cash_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_cash_counts_screen.dart';

final _now = DateTime(2026, 12, 17, 13);

FinanceAccount _account({
  required String id,
  required String name,
  bool archived = false,
  DateTime? opening,
}) => FinanceAccount(
  id: id,
  name: name,
  type: FinanceAccountType.cash,
  openingBalancePaise: 1000,
  openingBalanceDate: opening ?? DateTime.utc(2026),
  isArchived: archived,
  createdAt: _now,
  updatedAt: _now,
);

CashCount _count(int id, DateTime day, int counted, int ledger) =>
    CashCount(id, day, _now, counted, ledger);

class _Accounts extends Fake implements FinanceAccountRepository {
  _Accounts(this.accounts, {this.failFirst = false, this.gate});

  final List<FinanceAccount> accounts;
  final bool failFirst;
  final Completer<void>? gate;
  int calls = 0;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    calls++;
    if (gate != null) await gate!.future;
    if (failFirst && calls == 1) throw Exception('accounts unavailable');
    return accounts;
  }
}

class _Cash extends Fake implements FinanceCashRepository {
  _Cash({
    List<CashDenomination> denominationItems = const [],
    this.failFirstHistory = false,
    this.failFirstLines = false,
    this.recordGate,
    this.ledgerPaise = 1000,
  }) : denominationItems = List.of(denominationItems);

  final List<CashDenomination> denominationItems;
  final bool failFirstHistory;
  final bool failFirstLines;
  final Completer<CashCount>? recordGate;
  final int ledgerPaise;
  final countsByAccount = <String, List<CashCount>>{};
  final recorded = <Map<CashDenomination, int>>[];
  final historyRequests = <({String account, int page})>[];
  int linesCalls = 0;
  int _nextId = 1;

  @override
  Future<List<CashDenomination>> denominations() async =>
      List.of(denominationItems);

  @override
  Future<CashCount> recordCount(
    String accountId,
    DateTime date,
    Map<CashDenomination, int> quantities,
  ) async {
    // Mirror the repository contract: validate before admitting the write.
    if (quantities.isEmpty) {
      throw const FormatException(
        'Enter at least one quantity, including zero.',
      );
    }
    final counted = cashTotal(quantities);
    final count = CashCount(_nextId++, date, _now, counted, ledgerPaise);
    (countsByAccount[accountId] ??= <CashCount>[]).insert(0, count);
    recorded.add(Map.of(quantities));
    if (recordGate != null) return recordGate!.future;
    return count;
  }

  @override
  Future<List<CashCount>> history(String accountId, {int page = 0}) async {
    historyRequests.add((account: accountId, page: page));
    if (failFirstHistory && historyRequests.length == 1) {
      throw Exception('history unavailable');
    }
    final all = List.of(countsByAccount[accountId] ?? const <CashCount>[]);
    final start = page * 20;
    if (start >= all.length) return const [];
    return all.skip(start).take(21).toList();
  }

  @override
  Future<List<({CashKind kind, int value, int quantity})>> lines(int id) async {
    linesCalls++;
    if (failFirstLines && linesCalls == 1) {
      throw Exception('lines unavailable');
    }
    return [(kind: CashKind.note, value: 500, quantity: 2)];
  }
}

void _viewport(WidgetTester tester, double width, double height) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, height);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(
  WidgetTester tester, {
  required _Cash cash,
  required _Accounts accounts,
  ThemeData? theme,
  TextScaler textScaler = const TextScaler.linear(1),
  EdgeInsets padding = const EdgeInsets.fromLTRB(12, 24, 12, 18),
  EdgeInsets viewInsets = EdgeInsets.zero,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        financeCashRepositoryProvider.overrideWithValue(cash),
        financeAccountRepositoryProvider.overrideWithValue(accounts),
        financeTransactionClockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: textScaler,
            padding: padding,
            viewInsets: viewInsets,
          ),
          child: child!,
        ),
        home: const FinanceCashCountsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _selectAccount(WidgetTester tester, String itemLabel) async {
  final dropdown = find.byType(DropdownButton<String>);
  if (dropdown.evaluate().isEmpty) {
    // Large text scales can push the selector past the lazy build window;
    // jumping to the end builds it and keeps it fully visible.
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(itemLabel).last);
  await tester.pumpAndSettle();
}

Future<void> _enterQuantity(
  WidgetTester tester,
  String value, {
  int field = 0,
}) async {
  final fields = find.byType(TextFormField);
  // Lazy lists may not have built the requested field yet; an indexed
  // finder is not isEmpty-safe, so scroll until the field exists first.
  var attempts = 0;
  while (fields.evaluate().length <= field && attempts < 50) {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -100));
    await tester.pumpAndSettle();
    attempts++;
  }
  expect(
    fields.evaluate().length,
    greaterThan(field),
    reason: 'quantity field $field was never built',
  );
  await tester.enterText(fields.at(field), value);
  await tester.pumpAndSettle();
}

Future<void> _revealSave(WidgetTester tester) async {
  final save = find.text('Save count');
  await tester.scrollUntilVisible(
    save,
    80,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(save);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'archived cash account shows history only and never the count form',
    (tester) async {
      _viewport(tester, 400, 800);
      final cash =
          _Cash(
              denominationItems: [
                const CashDenomination(1, CashKind.note, 500),
              ],
            )
            ..countsByAccount['old'] = [
              _count(1, DateTime.utc(2026, 12, 1), 50000, 40000),
            ];
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([
          _account(id: 'new', name: 'Pocket'),
          _account(id: 'old', name: 'Old Wallet', archived: true),
        ]),
      );
      await _selectAccount(tester, 'Old Wallet (archived)');
      expect(find.text('Archived account · History only'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
      expect(find.text('Save count'), findsNothing);
      expect(find.textContaining('Count date ·'), findsNothing);
      expect(find.text('Count history'), findsOneWidget);
      expect(find.textContaining('₹500.00'), findsOneWidget);
      expect(cash.historyRequests.single.account, 'old');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account load failure offers retry and recovers to the selector',
    (tester) async {
      _viewport(tester, 400, 800);
      final accounts = _Accounts([
        _account(id: 'cash', name: 'Pocket'),
      ], failFirst: true);
      await _pump(tester, cash: _Cash(), accounts: accounts);
      expect(find.text('Could not load accounts.'), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButton<String>), findsOneWidget);
      expect(accounts.calls, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'initial account loading shows progress, then the account selector',
    (tester) async {
      _viewport(tester, 400, 800);
      final gate = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            financeCashRepositoryProvider.overrideWithValue(_Cash()),
            financeAccountRepositoryProvider.overrideWithValue(
              _Accounts([_account(id: 'cash', name: 'Pocket')], gate: gate),
            ),
            financeTransactionClockProvider.overrideWithValue(() => _now),
          ],
          child: MaterialApp(home: const FinanceCashCountsScreen()),
        ),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(DropdownButton<String>), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty accounts, denominations and history states stay distinct',
    (tester) async {
      _viewport(tester, 400, 800);
      await _pump(tester, cash: _Cash(), accounts: _Accounts([]));
      expect(
        find.text('Add a cash account in Finance to record a count.'),
        findsOneWidget,
      );
      expect(find.byType(DropdownButton<String>), findsNothing);

      final cash = _Cash();
      cash.countsByAccount['cash'] = [];
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
      );
      await _selectAccount(tester, 'Pocket');
      expect(
        find.text('Add denominations in Cash tracker first.'),
        findsOneWidget,
      );
      expect(find.text('No cash counts yet.'), findsOneWidget);
      expect(find.text('Save count'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'history paginates newer and older counts with exact page requests',
    (tester) async {
      _viewport(tester, 400, 1400);
      final cash = _Cash();
      cash.countsByAccount['cash'] = [
        for (var i = 25; i >= 1; i--)
          _count(
            i,
            DateTime.utc(2026, 11, 1).add(Duration(days: i)),
            i * 100000,
            100000,
          ),
      ];
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
      );
      await _selectAccount(tester, 'Pocket');
      expect(find.byType(ExpansionTile), findsNWidgets(20));
      await tester.scrollUntilVisible(
        find.text('Older counts'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Older counts'));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNWidgets(5));
      expect(find.text('Older counts'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Newer counts'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Newer counts'));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsNWidgets(20));
      expect(cash.historyRequests.map((request) => request.page).toList(), [
        0,
        1,
        0,
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('history failure offers retry and recovers to the count tiles', (
    tester,
  ) async {
    _viewport(tester, 400, 800);
    final cash = _Cash(failFirstHistory: true)
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 500))
      ..countsByAccount['cash'] = [
        _count(7, DateTime.utc(2026, 12, 5), 777700, 100000),
      ];
    await _pump(
      tester,
      cash: cash,
      accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
    );
    await _selectAccount(tester, 'Pocket');
    expect(find.text('Unable to load count history.'), findsOneWidget);
    expect(find.text('Retry history'), findsOneWidget);
    await tester.tap(find.text('Retry history'));
    await tester.pumpAndSettle();
    expect(find.textContaining('₹7,777.00'), findsOneWidget);
    expect(cash.historyRequests.length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'denomination line failure offers retry inside an expanded count',
    (tester) async {
      _viewport(tester, 400, 1200);
      final cash = _Cash(failFirstLines: true)
        ..denominationItems.add(const CashDenomination(1, CashKind.note, 500))
        ..countsByAccount['cash'] = [
          _count(9, DateTime.utc(2026, 12, 6), 900000, 100000),
        ];
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
      );
      await _selectAccount(tester, 'Pocket');
      await tester.tap(find.byType(ExpansionTile));
      await tester.pumpAndSettle();
      expect(find.text('Unable to load count details.'), findsOneWidget);
      final retry = find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.text('Retry'),
      );
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('note · ₹5.00 × 2'), findsOneWidget);
      expect(cash.linesCalls, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'save is guarded while a count is in flight and resets after success',
    (tester) async {
      _viewport(tester, 400, 800);
      final gate = Completer<CashCount>();
      final cash = _Cash(recordGate: gate, ledgerPaise: 0)
        ..denominationItems.add(const CashDenomination(1, CashKind.note, 500));
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
      );
      await _selectAccount(tester, 'Pocket');
      await _enterQuantity(tester, '2');
      await _revealSave(tester);
      final save = find.text('Save count');
      final button = find.widgetWithText(FilledButton, 'Save count');
      await tester.tap(save);
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(save, warnIfMissed: false);
      await tester.pump();
      expect(cash.recorded.length, 1);
      gate.complete(CashCount(1, DateTime(2026, 12, 17), _now, 1000, 0));
      await tester.pumpAndSettle();
      expect(cash.recorded.length, 1);
      expect(find.textContaining('Count saved.'), findsOneWidget);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('counted total, saved variance and history amounts are exact', (
    tester,
  ) async {
    _viewport(tester, 400, 900);
    final cash = _Cash(ledgerPaise: 1000)
      ..denominationItems.addAll([
        const CashDenomination(1, CashKind.note, 500),
        const CashDenomination(2, CashKind.coin, 250),
      ]);
    await _pump(
      tester,
      cash: cash,
      accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
    );
    await _selectAccount(tester, 'Pocket');
    expect(find.textContaining('Count date · Dec 17'), findsOneWidget);
    await _enterQuantity(tester, '2');
    await _enterQuantity(tester, '3', field: 1);
    await tester.pumpAndSettle();
    expect(find.text('Counted · ₹17.50'), findsOneWidget);
    await _revealSave(tester);
    await tester.tap(find.text('Save count'));
    await tester.pumpAndSettle();
    expect(find.text('Count saved. Variance: ₹7.50'), findsOneWidget);
    expect(find.textContaining('₹17.50'), findsOneWidget);
    expect(find.textContaining('Ledger snapshot · ₹10.00'), findsOneWidget);
    expect(find.textContaining('Variance · ₹7.50'), findsOneWidget);
    // A second count on the same day: coin only, negative variance.
    await _enterQuantity(tester, '1', field: 1);
    await _revealSave(tester);
    await tester.tap(find.text('Save count'));
    await tester.pumpAndSettle();
    expect(find.text('Count saved. Variance: -₹7.50'), findsOneWidget);
    // Scope tile assertions: the Coin denomination label also contains ₹2.50.
    await tester.scrollUntilVisible(
      find.textContaining('₹17.50'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.textContaining('₹2.50'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ExpansionTile),
        matching: find.textContaining('₹17.50'),
      ),
      findsOneWidget,
    );
    expect(cash.recorded.length, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invalid quantities are rejected before any write', (
    tester,
  ) async {
    _viewport(tester, 400, 800);
    final cash = _Cash()
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 500));
    await _pump(
      tester,
      cash: cash,
      accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
    );
    await _selectAccount(tester, 'Pocket');
    await _enterQuantity(tester, 'abc');
    expect(
      find.textContaining('Use whole, non-negative quantities.'),
      findsOneWidget,
    );
    await _enterQuantity(tester, '9999999999999999');
    expect(
      find.textContaining('Count exceeds the supported amount.'),
      findsOneWidget,
    );
    await _revealSave(tester);
    await tester.tap(find.text('Save count'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Count exceeds the supported amount.'),
      findsWidgets,
    );
    expect(cash.recorded, isEmpty);
    // A blank entry must still be rejected by the repository contract.
    await _enterQuantity(tester, '');
    await tester.tap(find.text('Save count'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter at least one quantity, including zero.'),
      findsOneWidget,
    );
    expect(cash.recorded, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'count flow renders and saves in the dark theme without exceptions',
    (tester) async {
      _viewport(tester, 400, 800);
      final cash = _Cash(ledgerPaise: 100)
        ..denominationItems.add(const CashDenomination(1, CashKind.note, 100));
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
        theme: ThemeData.dark(),
      );
      await _selectAccount(tester, 'Pocket');
      await _enterQuantity(tester, '3');
      await _revealSave(tester);
      await tester.tap(find.text('Save count'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Count saved. Variance: ₹2.00'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('count form stays reachable at 2x text on a narrow screen', (
    tester,
  ) async {
    _viewport(tester, 320, 640);
    final cash = _Cash()
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 100));
    await _pump(
      tester,
      cash: cash,
      accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
      textScaler: const TextScaler.linear(2),
    );
    await _selectAccount(tester, 'Pocket');
    await _enterQuantity(tester, '2');
    await _revealSave(tester);
    final save = find.text('Save count');
    expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(640));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('Count saved.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('count form stays reachable in a short landscape viewport', (
    tester,
  ) async {
    _viewport(tester, 800, 360);
    final cash = _Cash()
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 100));
    await _pump(
      tester,
      cash: cash,
      accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
    );
    await _selectAccount(tester, 'Pocket');
    await _enterQuantity(tester, '2');
    await _revealSave(tester);
    await tester.tap(find.text('Save count'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Count saved.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'save stays above a large keyboard inset and safe area is respected',
    (tester) async {
      _viewport(tester, 340, 680);
      final cash = _Cash()
        ..denominationItems.add(const CashDenomination(1, CashKind.note, 100));
      await _pump(
        tester,
        cash: cash,
        accounts: _Accounts([_account(id: 'cash', name: 'Pocket')]),
        padding: const EdgeInsets.fromLTRB(12, 32, 12, 24),
        viewInsets: const EdgeInsets.only(bottom: 260),
      );
      await _selectAccount(tester, 'Pocket');
      await _enterQuantity(tester, '2');
      await _revealSave(tester);
      final save = find.text('Save count');
      expect(tester.getBottomRight(save).dy, lessThanOrEqualTo(428));
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('Count saved.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sessions do not leak counts or accounts between containers', (
    tester,
  ) async {
    _viewport(tester, 400, 800);
    final cashA = _Cash()
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 500));
    cashA.countsByAccount['a'] = [
      _count(1, DateTime.utc(2026, 12, 5), 111100, 100000),
    ];
    await _pump(
      tester,
      cash: cashA,
      accounts: _Accounts([_account(id: 'a', name: 'Pocket A')]),
    );
    await _selectAccount(tester, 'Pocket A');
    expect(find.textContaining('₹1,111.00'), findsOneWidget);

    final cashB = _Cash()
      ..denominationItems.add(const CashDenomination(1, CashKind.note, 500));
    cashB.countsByAccount['b'] = [
      _count(2, DateTime.utc(2026, 12, 6), 222200, 100000),
    ];
    await _pump(
      tester,
      cash: cashB,
      accounts: _Accounts([_account(id: 'b', name: 'Pocket B')]),
    );
    await _selectAccount(tester, 'Pocket B');
    expect(find.textContaining('₹2,222.00'), findsOneWidget);
    expect(find.textContaining('₹1,111.00'), findsNothing);
    expect(find.text('Pocket A'), findsNothing);
    expect(cashB.historyRequests.last.account, 'b');
    expect(cashA.historyRequests.length, 1);
    expect(tester.takeException(), isNull);
  });
}
