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
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_trashed_transactions_screen.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

// AT-06 sub-step 5 (5.7): the Recently Deleted rows keep their correction
// labels and balance direction — a refund returns money (+) and a reversal
// takes income back (-); they are never presented as ordinary income or
// expense (proposal section 18.2). Loading the screen must also stay
// strictly read-only against the ledger.

final _date = DateTime(2026, 12, 12);
final _deleted = DateTime(2026, 12, 20);

FinanceTransaction _entry(
  String id, {
  required FinanceTransactionType type,
  required int amountPaise,
  String accountId = 'cash',
  String? categoryId,
  String? destinationAccountId,
  String? referenceTransactionId,
}) => FinanceTransaction(
  id: id,
  accountId: accountId,
  categoryId: categoryId,
  destinationAccountId: destinationAccountId,
  type: type,
  amountPaise: amountPaise,
  referenceTransactionId: referenceTransactionId,
  transactionDate: _date,
  createdAt: _date,
  updatedAt: _date,
  deletedAt: _deleted,
);

class _Page extends Fake implements FinanceTransactionPage {
  _Page(this.entries);

  @override
  final List<FinanceTransaction> entries;

  @override
  FinanceTransactionCursor? get next => null;
}

class _Deleted extends Fake implements FinanceTransactionRepository {
  final calls = <String>[];
  List<FinanceTransaction> entries = [];
  bool failLoad = false;

  @override
  Future<FinanceTransactionPage> getDeletedHistory({
    FinanceTransactionCursor? after,
    int limit = 50,
  }) async {
    calls.add('getDeletedHistory');
    if (failLoad) throw StateError('fixture unavailable');
    return _Page(entries);
  }
}

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [
    FinanceAccount(
      id: 'cash',
      name: 'Wallet',
      type: FinanceAccountType.cash,
      openingBalancePaise: 0,
      openingBalanceDate: _date,
      createdAt: _date,
      updatedAt: _date,
    ),
    FinanceAccount(
      id: 'reserve',
      name: 'Reserve',
      type: FinanceAccountType.cash,
      openingBalancePaise: 0,
      openingBalanceDate: _date,
      createdAt: _date,
      updatedAt: _date,
    ),
  ];
}

class _Categories extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    FinanceCategory(
      id: 'Groceries',
      name: 'Groceries',
      type: FinanceCategoryType.expense,
      createdAt: _date,
      updatedAt: _date,
    ),
    FinanceCategory(
      id: 'Salary',
      name: 'Salary',
      type: FinanceCategoryType.income,
      createdAt: _date,
      updatedAt: _date,
    ),
  ];
}

void main() {
  late _Deleted repo;

  Future<void> mount(WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
        financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
        financeTransactionRepositoryProvider.overrideWithValue(repo),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: FinanceTrashedTransactionsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() {
    repo = _Deleted();
  });

  testWidgets(
    'correction rows keep labels and direction; loading reads the ledger '
    'only',
    (tester) async {
      // Roomy viewport: the list builds lazily and every row is asserted.
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 2400);
      addTearDown(tester.view.reset);
      repo.entries = [
        _entry(
          'refund-row',
          type: FinanceTransactionType.expenseRefund,
          amountPaise: 100000,
          categoryId: 'Groceries',
          referenceTransactionId: 'orig-row',
        ),
        _entry(
          'reversal-row',
          type: FinanceTransactionType.incomeReversal,
          amountPaise: 60000,
          categoryId: 'Salary',
          referenceTransactionId: 'orig-income',
        ),
        _entry(
          'expense-row',
          type: FinanceTransactionType.expense,
          amountPaise: 300,
          categoryId: 'Groceries',
        ),
        _entry(
          'income-row',
          type: FinanceTransactionType.income,
          amountPaise: 200,
          categoryId: 'Salary',
        ),
        _entry(
          'transfer-row',
          type: FinanceTransactionType.transfer,
          amountPaise: 50000,
          destinationAccountId: 'reserve',
        ),
      ];
      await mount(tester);

      // Corrections keep their proper labels and balance direction.
      expect(
        find.text('Expense refund · +${MoneyUtils.formatPaise(100000)}'),
        findsOneWidget,
      );
      expect(
        find.text('Income reversal · ${MoneyUtils.formatPaise(-60000)}'),
        findsOneWidget,
      );
      // Ordinary rows are unchanged.
      expect(
        find.text('Expense · ${MoneyUtils.formatPaise(-300)}'),
        findsOneWidget,
      );
      expect(
        find.text('Income · +${MoneyUtils.formatPaise(200)}'),
        findsOneWidget,
      );
      // A transfer stays an unsigned amount under its own title.
      expect(find.text('Account transfer'), findsOneWidget);
      expect(find.text(MoneyUtils.formatPaise(50000)), findsOneWidget);
      // A correction is never presented as ordinary income or expense.
      expect(
        find.text('Income · +${MoneyUtils.formatPaise(100000)}'),
        findsNothing,
      );
      expect(
        find.text('Expense · ${MoneyUtils.formatPaise(-60000)}'),
        findsNothing,
      );

      // Every row carries its recorded and deleted dates and one restore
      // control; nothing was acted on.
      expect(find.textContaining('Recorded '), findsNWidgets(5));
      expect(find.textContaining('Deleted '), findsNWidgets(5));
      expect(find.widgetWithText(TextButton, 'Restore'), findsNWidgets(5));

      // Loading is strictly read-only: no history query, no deletion and
      // no restore ever touched the ledger.
      expect(repo.calls, ['getDeletedHistory']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty state explains that nothing was deleted', (tester) async {
    await mount(tester);
    expect(find.text('No deleted transactions.'), findsOneWidget);
    expect(repo.calls, ['getDeletedHistory']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed load retries without acting', (tester) async {
    repo.failLoad = true;
    await mount(tester);
    expect(find.text('Could not load Recently Deleted.'), findsOneWidget);
    expect(find.text('No deleted transactions.'), findsNothing);

    repo.failLoad = false;
    repo.entries = [
      _entry(
        'refund-row',
        type: FinanceTransactionType.expenseRefund,
        amountPaise: 100000,
        categoryId: 'Groceries',
        referenceTransactionId: 'orig-row',
      ),
    ];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('Expense refund · +${MoneyUtils.formatPaise(100000)}'),
      findsOneWidget,
    );
    // Two reads total: the failing load and the retry. Every one of them
    // is a plain history read — the screen never acted on the ledger.
    expect(repo.calls, List.filled(2, 'getDeletedHistory'));
    expect(tester.takeException(), isNull);
  });
}
