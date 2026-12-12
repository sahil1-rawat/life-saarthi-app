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
        ],
        child: MaterialApp(home: home),
      ),
    );

void main() {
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
