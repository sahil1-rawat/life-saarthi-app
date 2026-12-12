import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transactions_screen.dart';

final _date = DateTime(2026, 12, 12);

FinanceAccount _account(String id, {bool archived = false}) => FinanceAccount(
  id: id,
  name: archived ? 'Old wallet' : 'Wallet',
  type: FinanceAccountType.cash,
  openingBalancePaise: 0,
  openingBalanceDate: _date,
  createdAt: _date,
  updatedAt: _date,
  isArchived: archived,
);

FinanceCategory _category(
  String id,
  FinanceCategoryType type, {
  bool archived = false,
}) => FinanceCategory(
  id: id,
  name: id,
  type: type,
  createdAt: _date,
  updatedAt: _date,
  isArchived: archived,
);

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [_account('cash'), _account('old', archived: true)];
}

class _Categories extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    _category('Groceries', FinanceCategoryType.expense),
    _category('Salary', FinanceCategoryType.income),
    _category('Old category', FinanceCategoryType.expense, archived: true),
  ];
}

class _Page extends Fake implements FinanceTransactionPage {
  _Page(this.entries);

  @override
  final List<FinanceTransaction> entries;

  @override
  FinanceTransactionCursor? get next => null;
}

class _Transactions extends Fake implements FinanceTransactionRepository {
  final requestedAccountIds = <String?>[];
  List<FinanceTransaction> entries = [];
  bool failHistory = false;

  final saves = <FinanceTransaction>[];
  bool failSave = false;
  Completer<void>? saveGate;

  @override
  FinanceTransaction newTransactionDraft({
    required String accountId,
    required String categoryId,
    required FinanceTransactionType type,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) => FinanceTransaction(
    id: 'created',
    accountId: accountId,
    categoryId: categoryId,
    type: type,
    amountPaise: amountPaise,
    transactionDate: transactionDate,
    createdAt: _date,
    updatedAt: _date,
    note: note,
  );

  @override
  Future<FinanceTransaction> createTransaction(FinanceTransaction draft) async {
    saves.add(draft);
    await saveGate?.future;
    if (failSave) throw StateError('fixture unavailable');
    entries = [draft, ...entries];
    return draft;
  }

  @override
  Future<FinanceTransactionPage> getHistory({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    FinanceTransactionCursor? after,
    int limit = 50,
  }) async {
    requestedAccountIds.add(accountId);
    if (failHistory) throw StateError('fixture unavailable');
    return _Page(
      entries
          .where((row) => accountId == null || row.accountId == accountId)
          .toList(),
    );
  }
}

Future<void> _mount(WidgetTester tester, _Transactions fixture, Widget home) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [
          financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
          financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
          financeTransactionRepositoryProvider.overrideWithValue(fixture),
          financeTransactionClockProvider.overrideWithValue(() => _date),
        ],
        child: MaterialApp(home: home),
      ),
    );

void main() {
  testWidgets(
    'Add validates exact amounts, retries the same ID, and reloads the history',
    (tester) async {
      final repo = _Transactions()..failSave = true;
      await _mount(
        tester,
        repo,
        const FinanceTransactionsScreen(accountId: 'cash'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Income'));
      await tester.pumpAndSettle();
      final category = find.byType(DropdownButtonFormField<String>).at(1);
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(find.text('Groceries'), findsNothing);
      expect(find.text('Old category'), findsNothing);
      await tester.tap(find.text('Salary').last);
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
      final note = find.widgetWithText(TextFormField, 'Note (optional)');
      final save = find.text('Save transaction');
      await tester.enterText(amount, '1.234');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.saves, isEmpty);
      expect(
        find.text('Enter a valid amount with up to two decimal places.'),
        findsOneWidget,
      );

      await tester.enterText(amount, '1.23');
      await tester.enterText(note, 'Fixture note');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.saves.single.amountPaise, 123);
      expect(find.text('Fixture note'), findsOneWidget);
      expect(
        find.text('Unable to save the transaction. Try again.'),
        findsOneWidget,
      );

      repo.failSave = false;
      final gate = repo.saveGate = Completer<void>();
      await tester.tap(save);
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      await tester.tap(find.text('Saving…'), warnIfMissed: false);
      await tester.pump();
      expect(repo.saves.map((draft) => draft.id), ['created', 'created']);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Income · ₹1.23'), findsOneWidget);
      expect(find.text('Fixture note'), findsOneWidget);
    },
  );

  testWidgets(
    'confirming discard preserves the draft until explicitly discarded',
    (tester) async {
      final repo = _Transactions();
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add transaction'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount (₹)'),
        '12.50',
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('12.50'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.text('No transactions found'), findsOneWidget);
      expect(repo.saves, isEmpty);
    },
  );

  testWidgets(
    'global history displays archived references and opens only once',
    (tester) async {
      final repo = _Transactions()
        ..entries = [
          FinanceTransaction(
            id: 'tx',
            accountId: 'old',
            categoryId: 'Old category',
            type: FinanceTransactionType.expense,
            amountPaise: 125,
            note: 'Receipt memo',
            transactionDate: _date,
            createdAt: _date,
            updatedAt: _date,
          ),
        ];
      await _mount(tester, repo, const FinanceAccountsScreen());
      await tester.pumpAndSettle();
      final entry = find.byTooltip('Transactions');
      final entryPosition = tester.getCenter(entry);
      await tester.tapAt(entryPosition);
      await tester.tapAt(entryPosition);
      await tester.pumpAndSettle();
      expect(find.byType(FinanceTransactionsScreen), findsOneWidget);
      expect(repo.requestedAccountIds, [null]);
      expect(find.text('Expense · ₹1.25'), findsOneWidget);
      expect(find.text('Old wallet (archived)'), findsOneWidget);
      expect(find.text('Old category (archived)'), findsOneWidget);
      expect(find.text('Sat, Dec 12'), findsOneWidget);
      expect(find.text('Receipt memo'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
    },
  );

  testWidgets('account link scopes history and failed reads can be retried', (
    tester,
  ) async {
    final repo = _Transactions()..failHistory = true;
    await _mount(tester, repo, const FinanceAccountsScreen());
    await tester.pumpAndSettle();
    final accountLink = find.byTooltip('Transaction history for Wallet');
    await tester.ensureVisible(accountLink);
    await tester.tap(accountLink);
    await tester.pumpAndSettle();
    expect(repo.requestedAccountIds, ['cash']);
    expect(find.text('Unable to load transactions.'), findsOneWidget);
    repo.failHistory = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repo.requestedAccountIds, ['cash', 'cash']);
    expect(find.text('No transactions found'), findsOneWidget);
  });
}
