import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/app_shell.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/auth/presentation/providers/profile_providers.dart';
import 'package:life_saarthi_app/features/dashboard/presentation/dashboard_screen.dart';
import 'package:life_saarthi_app/features/finance/data/database/finance_schema.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_savings_goal.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_budget_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_initialization_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_ledger_revision_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/add_finance_account_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/edit_finance_account_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_budgets_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_savings_goals_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transactions_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_type_tile.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_opening_balance_summary.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_ui.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:life_saarthi_app/features/tasks/presentation/providers/task_repository_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../tasks/fakes/fake_task_repository.dart';
import '../data/repositories/finance_account_repository_test.dart'
    show insertTransfer, makeAccount;

final _today = DateTime(2026, 12, 10, 12);
final _add = find.byTooltip('Add Account');
final _create = find.widgetWithText(FilledButton, 'Create Account');
final _save = find.widgetWithText(FilledButton, 'Save Changes');
const _nameLabel = 'Account name';
const _amountLabel = 'Opening balance';

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

TextField _textField(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label));

Finder _dateButton() => find.descendant(
  of: find.byType(FormField<DateTime>),
  matching: find.byType(TextButton),
);

Future<void> _settle(WidgetTester tester) => tester.pumpAndSettle(
  const Duration(milliseconds: 50),
  EnginePhase.sendSemanticsUpdate,
  const Duration(seconds: 5),
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await _settle(tester);
  await tester.tap(target);
  await _settle(tester);
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await _settle(tester);
}

Future<void> _draft(
  WidgetTester tester,
  String name,
  String type,
  String amount,
) async {
  await _tap(tester, _add);
  await _enter(tester, _nameLabel, name);
  await _tap(tester, find.widgetWithText(FinanceAccountTypeTile, type));
  await _enter(tester, _amountLabel, amount);
}

Future<void> _action(WidgetTester tester, String account, String action) async {
  await _tap(tester, find.byTooltip('Actions for $account'));
  await _tap(tester, find.text('$action account'));
  if (action == 'Archive' || action == 'Restore') {
    await _tap(tester, find.widgetWithText(FilledButton, '$action Account'));
  }
}

void _expectSummary(int paise, {required int active, required int archived}) {
  final summary = find.byType(FinanceOpeningBalanceSummary);
  for (final label in [
    'Total opening balance',
    MoneyUtils.formatPaise(paise),
    'Active accounts: $active',
    'Archived accounts: $archived',
  ]) {
    expect(
      find.descendant(
        of: summary,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.key != const ValueKey('finance-current-total') &&
              widget.data == label,
        ),
      ),
      findsOneWidget,
    );
  }
}

// Only the read immediately following a real SQLite mutation fails.
class _ReadFailureRepository extends FinanceAccountRepository {
  _ReadFailureRepository({
    required super.databaseService,
    required super.clock,
  });

  bool failNextRead = false;
  int failures = 0;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    if (failNextRead) {
      failNextRead = false;
      failures++;
      throw StateError('Injected post-commit read failure');
    }
    return super.getAccounts(filter: filter);
  }
}

class _FinanceHarness {
  _FinanceHarness(this.database);

  final DatabaseService database;
  final navigator = GlobalKey<NavigatorState>();
  final lifecycle = UserSessionLifecycle();
  DateTime now = _today;
  ProviderContainer? _container;

  ProviderContainer get container => _container!;
  FinanceAccountRepository get repository =>
      container.read(financeAccountRepositoryProvider);

  Future<void> mount(
    WidgetTester tester, {
    bool dashboard = false,
    FinanceAccountRepository? repository,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1200);
    _container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(database),
        financeAccountClockProvider.overrideWithValue(() => now),
        financeTransactionClockProvider.overrideWithValue(() => now),
        userSessionLifecycleProvider.overrideWithValue(lifecycle),
        if (repository != null)
          financeAccountRepositoryProvider.overrideWithValue(repository),
        if (dashboard)
          taskRepositoryProvider.overrideWithValue(FakeTaskRepository()),
        if (dashboard)
          profileAccountProvider.overrideWith((ref) => Stream.value(null)),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: UncontrolledProviderScope(
          container: container,
          child: Navigator(
            key: navigator,
            onGenerateRoute: (_) => MaterialPageRoute<void>(
              builder: (_) => dashboard
                  ? AppShell(
                      email: 'finance@example.test',
                      onSignOut: () async {},
                    )
                  : const FinanceAccountsScreen(),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    AppToast.dismiss();
    await tester.pumpWidget(const SizedBox.shrink());
    lifecycle.beginClose();
    _container?.dispose();
    _container = null;
    await tester.runAsync(database.close);
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }

  Future<List<Map<String, Object?>>> rows(String table) =>
      database.runOperation((db) => db.query(table, orderBy: 'id'));

  Future<List<FinanceAccount>> accounts() async => (await rows(
    FinanceSchema.accountsTable,
  )).map(FinanceAccount.fromMap).toList();
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late DatabaseFactory? previousFactory;
  late _FinanceHarness harness;

  setUp(() async {
    previousFactory = databaseFactoryOrNull;
    directory = await Directory.systemTemp.createTemp('finance_integration_');
    // Use a dedicated factory so the native SQLite callbacks run in the widget
    // test isolate and the tests can settle frames without wall-clock polling.
    final factory = createDatabaseFactoryFfi(noIsolate: true);
    await factory.setDatabasesPath(directory.path);
    databaseFactory = factory;
    harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
    await harness.database.database;
    addTearDown(() async {
      try {
        await harness.database.close();
      } finally {
        databaseFactory = previousFactory;
        await directory.delete(recursive: true);
      }
    });
  });

  void financeTest(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        await harness.unmount(tester);
      }
    });
  }

  financeTest(
    'transfer persists through search, endpoint edits, offline reopen and user isolation',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('bank', name: 'QA Bank', balance: 1000),
      );
      await harness.repository.createAccount(
        makeAccount(
          'wallet',
          name: 'QA Wallet',
          balance: 3000,
        ).copyWith(type: FinanceAccountType.wallet),
      );
      await harness.repository.createAccount(
        makeAccount(
          'cash',
          name: 'QA Cash',
          balance: 200,
        ).copyWith(type: FinanceAccountType.cash),
      );
      await harness.container
          .read(financeAccountNotifierProvider.notifier)
          .refresh();
      await _settle(tester);
      await _tap(tester, find.byTooltip('Transaction history for QA Bank'));
      await _tap(tester, find.byTooltip('Add transaction'));
      await _tap(tester, find.text('Transfer money'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>).last);
      await _tap(tester, find.text('QA Wallet').last);
      await _enter(tester, 'Amount (₹)', '1.29');
      await _enter(tester, 'Note (optional)', 'Reserve % allocation');
      await _tap(tester, find.text('Save Transfer'));
      expect(find.text('Sent · -₹1.29'), findsOneWidget);
      expect(find.text('₹8.71'), findsOneWidget);
      final original = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(original['category_id'], isNull);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Transfer'));
      await _enter(tester, 'Search transactions', 'RESERVE %');
      await tester.pump(const Duration(milliseconds: 350));
      await _settle(tester);
      expect(find.text('Reserve % allocation'), findsOneWidget);
      expect(find.text('Filtered totals'), findsNothing);
      await _tap(tester, find.byTooltip('Edit transfer'));
      await _tap(tester, find.text('Swap accounts'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>).last);
      await _tap(tester, find.text('QA Cash').last);
      await _enter(tester, 'Amount (₹)', '2.39');
      await _tap(tester, find.text('Save Transfer'));
      expect(find.text('Transfer updated.'), findsOneWidget);
      expect(find.text('₹10.00'), findsOneWidget);
      final edited = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(edited['id'], original['id']);
      expect(edited['transaction_date_ms'], original['transaction_date_ms']);
      expect(edited['created_at_ms'], original['created_at_ms']);
      expect(edited['account_id'], 'wallet');
      expect(edited['destination_account_id'], 'cash');
      final repo = harness.container.read(financeTransactionRepositoryProvider);
      expect(await repo.getAccountBalancePaise('bank'), 1000);
      expect(await repo.getAccountBalancePaise('wallet'), 2761);
      expect(await repo.getAccountBalancePaise('cash'), 439);
      expect(await repo.getSummary(), (incomePaise: 0, expensePaise: 0));

      await harness.unmount(tester);
      harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(tester, find.byTooltip('Transaction history for QA Cash'));
      expect(find.text('Received · +₹2.39'), findsOneWidget);
      expect(find.text('Reserve % allocation'), findsOneWidget);
      expect(
        (await harness.rows(FinanceSchema.transactionsTable)).single,
        edited,
      );
      await harness.unmount(tester);
      harness = _FinanceHarness(DatabaseService.forUser('finance-other'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(tester, find.byTooltip('Transactions'));
      expect(find.text('Reserve % allocation'), findsNothing);
      expect(find.text('No transactions found'), findsOneWidget);
    },
  );

  financeTest(
    'reports, analytics and budgets reconcile after an expense edit, deletion and restoration',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('bank', name: 'QA Bank', balance: 10000),
      );
      await harness.repository.createAccount(
        makeAccount('wallet', name: 'QA Wallet', balance: 2000),
      );
      await harness.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      await harness.container
          .read(financeCategoryNotifierProvider.notifier)
          .createCategory(
            FinanceCategory(
              id: 'report-food',
              name: 'QA Food',
              type: FinanceCategoryType.expense,
              createdAt: _today,
              updatedAt: _today,
            ),
          );
      final ledger = harness.container.read(
        financeTransactionRepositoryProvider,
      );
      await ledger.createTransaction(
        ledger.newTransactionDraft(
          accountId: 'bank',
          categoryId: 'report-food',
          type: FinanceTransactionType.expense,
          amountPaise: 250,
          transactionDate: _today,
          note: 'Report fixture expense',
        ),
      );
      await ledger.createTransfer(
        ledger.newTransferDraft(
          fromAccountId: 'bank',
          toAccountId: 'wallet',
          amountPaise: 150,
          transactionDate: _today,
          note: 'Internal transfer fixture',
        ),
      );
      await harness.repository.archiveAccount('wallet');
      final budgets = harness.container.read(financeBudgetRepositoryProvider);
      await budgets.createBudget(
        id: 'monthly',
        month: _today,
        limitPaise: 1000,
      );
      await harness.container
          .read(financeAccountNotifierProvider.notifier)
          .refresh();
      await _settle(tester);

      await _tap(tester, find.byTooltip('Finance tools'));
      await _tap(tester, find.text('Reports'));
      expect(find.text('₹117.50'), findsOneWidget);
      expect(find.text('Includes archived accounts'), findsOneWidget);
      expect(
        (await budgets.getProgress(_today)).single.spentPaise,
        BigInt.from(250),
      );
      await _tap(tester, find.text('View transactions'));
      expect(find.text('Report fixture expense'), findsOneWidget);
      await _tap(tester, find.byTooltip('Edit transaction'));
      await _enter(tester, 'Amount (₹)', '3.25');
      await _tap(tester, find.text('Save Expense'));
      await _tap(tester, find.byTooltip('Delete transaction'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      await tester.pageBack();
      await _settle(tester);
      expect(find.widgetWithText(FinanceAmount, '₹120.00'), findsOneWidget);
      expect(
        (await budgets.getProgress(_today)).single.spentPaise,
        BigInt.zero,
      );

      await _tap(tester, find.text('View transactions'));
      await _tap(tester, find.byTooltip('Recently Deleted'));
      await _tap(tester, find.text('Restore'));
      await tester.pageBack();
      await _settle(tester);
      expect(find.text('Report fixture expense'), findsOneWidget);
      await tester.pageBack();
      await _settle(tester);
      expect(find.text('₹116.75'), findsOneWidget);
      expect(
        (await budgets.getProgress(_today)).single.spentPaise,
        BigInt.from(325),
      );
      expect(
        (await harness.rows(FinanceSchema.transactionsTable)),
        hasLength(2),
      );
      await tester.pageBack();
      await _settle(tester);
      await _tap(tester, find.byTooltip('Finance tools'));
      await _tap(tester, find.text('Analytics'));
      expect(find.text('Spending by category'), findsOneWidget);
      expect(find.text('₹3.25'), findsWidgets);
      await _tap(tester, find.text('QA Food'));
      expect(find.text('Report fixture expense'), findsOneWidget);
      expect(find.text('Internal transfer fixture'), findsNothing);
      final history = tester.widget<FinanceTransactionsScreen>(
        find.byType(FinanceTransactionsScreen),
      );
      expect(history.initialType, FinanceTransactionType.expense);
      expect(history.initialCategoryId, 'report-food');
    },
  );

  financeTest(
    'virtual savings preserve the SQLite ledger and keep archived event history readable',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('bank', name: 'QA Bank', balance: 10000),
      );
      final ledger = harness.container.read(
        financeTransactionRepositoryProvider,
      );
      final baseline = harness.container.read(financeLedgerRevisionProvider);
      await _tap(tester, find.byTooltip('Finance tools'));
      await _tap(tester, find.text('Savings goals'));
      final screen = tester.element(find.byType(FinanceSavingsGoalsScreen));
      expect(Navigator.of(screen), same(harness.navigator.currentState));
      await _tap(tester, find.text('Add goal'));
      await _enter(tester, 'Goal name', 'QA rainy day');
      await _enter(tester, 'Target (₹)', '5.00');
      await _tap(tester, find.text('Save goal'));
      await _tap(tester, find.text('QA rainy day'));
      await _tap(tester, find.text('Record event'));
      await _enter(tester, 'Amount (₹)', '6.25');
      await _tap(tester, find.text('Save event'));
      expect(find.text('Remaining ₹0.00'), findsOneWidget);
      expect(find.text('Contribution  +₹6.25'), findsOneWidget);

      Future<void> selectEvent(String name) async {
        await _tap(tester, find.text('Record event'));
        await _tap(
          tester,
          find.byType(DropdownButtonFormField<FinanceSavingsEventType>),
        );
        await _tap(tester, find.text(name).last);
      }

      await selectEvent('Release');
      await _enter(tester, 'Amount (₹)', '2.00');
      await _tap(tester, find.text('Save event'));
      expect(find.text('Remaining ₹0.75'), findsOneWidget);
      await selectEvent('Correction');
      await _tap(tester, find.text('Reduce allocation'));
      await _enter(tester, 'Amount (₹)', '9.00');
      await _tap(tester, find.text('Save event'));
      expect(
        find.text('This amount would reduce the allocation below zero.'),
        findsOneWidget,
      );
      await _enter(tester, 'Amount (₹)', '0.05');
      await _tap(tester, find.text('Save event'));
      expect(find.text('Remaining ₹0.80'), findsOneWidget);
      await _tap(tester, find.text('Edit goal'));
      await _enter(tester, 'Goal name', 'Rainy day fund');
      await _tap(tester, find.text('Save goal'));
      expect(find.text('Rainy day fund'), findsOneWidget);
      await _tap(tester, find.text('Archive goal'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Archive'));
      expect(find.text('Archived · Read-only'), findsOneWidget);
      expect(find.text('Record event'), findsNothing);
      expect(find.text('Release  -₹2.00'), findsOneWidget);
      expect(await ledger.getAccountBalancePaise('bank'), 10000);
      expect(await harness.rows(FinanceSchema.transactionsTable), isEmpty);
      expect(harness.container.read(financeLedgerRevisionProvider), baseline);

      await harness.unmount(tester);
      harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(tester, find.byTooltip('Finance tools'));
      await _tap(tester, find.text('Savings goals'));
      expect(find.text('Archived goals'), findsOneWidget);
      await _tap(tester, find.text('Rainy day fund'));
      expect(find.text('Correction  -₹0.05'), findsOneWidget);
      expect(
        await harness.rows(FinanceSchema.savingsEventsTable),
        hasLength(3),
      );
    },
  );

  financeTest(
    'budget reconciles committed expense edits, deletion and restoration from Finance screens',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('bank', name: 'QA Bank', balance: 20000),
      );
      await harness.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      await harness.container
          .read(financeCategoryNotifierProvider.notifier)
          .createCategory(
            FinanceCategory(
              id: 'budget-grocery',
              name: 'QA Groceries',
              type: FinanceCategoryType.expense,
              createdAt: _today,
              updatedAt: _today,
            ),
          );
      await harness.container
          .read(financeAccountNotifierProvider.notifier)
          .refresh();
      await _settle(tester);
      await _tap(tester, find.byTooltip('Finance tools'));
      await _tap(tester, find.text('Budgets'));
      final screen = tester.element(find.byType(FinanceBudgetsScreen));
      expect(Navigator.of(screen), same(harness.navigator.currentState));
      await _tap(tester, find.text('Add budget'));
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Expense category'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text('QA Groceries').last);
      await _enter(tester, 'Limit (₹)', '100.00');
      await _tap(tester, find.text('Save budget'));
      expect(find.text('Budget added.'), findsOneWidget);
      expect(find.text('Spent ₹0.00'), findsOneWidget);

      final provider = financeBudgetProgressProvider(DateTime.utc(2026, 12));
      final subscription = harness.container.listen(provider, (_, _) {});
      try {
        Future<void> checkSpent(int paise, FinanceBudgetStatus status) async {
          final result = (await harness.container.read(provider.future)).single;
          expect(result.spentPaise, BigInt.from(paise));
          expect(result.status, status);
          expect(result.budget.limitPaise, 10000);
          expect(result.budget.categoryId, 'budget-grocery');
        }

        await tester.pageBack();
        await _settle(tester);
        await _tap(tester, find.byTooltip('Transaction history for QA Bank'));
        await _tap(tester, find.byTooltip('Add transaction'));
        await _tap(tester, find.text('Add income or expense'));
        await _tap(tester, find.byType(DropdownButtonFormField<String>).at(1));
        await _tap(tester, find.text('QA Groceries').last);
        await _enter(tester, 'Amount (₹)', '79.99');
        await _tap(tester, find.text('Save Expense'));
        await checkSpent(7999, FinanceBudgetStatus.withinLimit);

        final revision = harness.container.read(financeLedgerRevisionProvider);
        await _tap(tester, find.byTooltip('Edit transaction'));
        await _enter(tester, 'Note (optional)', 'Household order');
        await _tap(tester, find.text('Save Expense'));
        expect(harness.container.read(financeLedgerRevisionProvider), revision);
        await checkSpent(7999, FinanceBudgetStatus.withinLimit);

        await _tap(tester, find.byTooltip('Edit transaction'));
        await _enter(tester, 'Amount (₹)', '80.00');
        await _tap(tester, find.text('Save Expense'));
        await checkSpent(8000, FinanceBudgetStatus.nearLimit);
        await _tap(tester, find.byTooltip('Delete transaction'));
        await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
        await checkSpent(0, FinanceBudgetStatus.withinLimit);
        await _tap(tester, find.byTooltip('Recently Deleted'));
        await _tap(tester, find.text('Restore'));
        await checkSpent(8000, FinanceBudgetStatus.nearLimit);
        expect(
          (await harness.rows(
            FinanceSchema.transactionsTable,
          )).single['amount_paise'],
          8000,
        );
      } finally {
        subscription.close();
      }
    },
  );

  financeTest(
    'trash survives reopening, stays isolated and restores both exact transfer effects',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('bank', name: 'QA Bank', balance: 1000),
      );
      await harness.repository.createAccount(
        makeAccount(
          'cash',
          name: 'QA Cash',
          balance: 500,
        ).copyWith(type: FinanceAccountType.cash),
      );
      final repo = harness.container.read(financeTransactionRepositoryProvider);
      final entry = await repo.createTransfer(
        repo.newTransferDraft(
          fromAccountId: 'bank',
          toAccountId: 'cash',
          amountPaise: 129,
          transactionDate: _today,
          note: 'Recovery fixture',
        ),
      );
      await harness.container
          .read(financeAccountNotifierProvider.notifier)
          .refresh();
      await _settle(tester);
      await _tap(tester, find.byTooltip('Transaction history for QA Bank'));
      expect(find.text('Sent · -₹1.29'), findsOneWidget);
      expect(find.text('₹8.71'), findsOneWidget);
      await _tap(tester, find.byTooltip('Delete transfer'));
      await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
      expect(find.text('₹10.00'), findsOneWidget);
      expect(find.text('No transactions found'), findsOneWidget);
      expect(await repo.getAccountBalancePaise('cash'), 500);
      expect(await repo.getSummary(), (incomePaise: 0, expensePaise: 0));
      final tombstone = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(tombstone['id'], entry.id);
      expect(tombstone['deleted_at_ms'], isNotNull);

      await harness.unmount(tester);
      await expectLater(repo.getDeletedHistory(), throwsStateError);
      harness = _FinanceHarness(DatabaseService.forUser('finance-other'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(tester, find.byTooltip('Transactions'));
      await _tap(tester, find.byTooltip('Recently Deleted'));
      expect(find.text('No deleted transactions.'), findsOneWidget);
      expect(find.text('Recovery fixture'), findsNothing);
      await harness.unmount(tester);

      harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(tester, find.byTooltip('Transaction history for QA Cash'));
      expect(find.text('₹5.00'), findsOneWidget);
      await _tap(tester, find.byTooltip('Recently Deleted'));
      expect(find.text('Recovery fixture'), findsOneWidget);
      await _tap(tester, find.text('Restore'));
      expect(find.text('Transfer restored.'), findsOneWidget);
      await tester.pageBack();
      await _settle(tester);
      expect(find.text('Received · +₹1.29'), findsOneWidget);
      expect(find.text('₹6.29'), findsOneWidget);
      final restored = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(restored['deleted_at_ms'], isNull);
      expect(
        restored['updated_at_ms'] as int,
        greaterThan(tombstone['updated_at_ms'] as int),
      );
      expect(restored, {
        ...entry.toMap(),
        'updated_at_ms': restored['updated_at_ms'],
      });
      final reopened = harness.container.read(
        financeTransactionRepositoryProvider,
      );
      expect(await reopened.getAccountBalancePaise('bank'), 871);
      expect(await reopened.getSummary(), (incomePaise: 0, expensePaise: 0));
    },
  );

  financeTest(
    'ordinary transaction survives add, history, reassignment, literal search and session reopen',
    (tester) async {
      await harness.mount(tester);
      await harness.repository.createAccount(
        makeAccount('payer', name: 'Payer wallet', balance: 1000),
      );
      await harness.repository.createAccount(
        makeAccount('reserve', name: 'Reserve wallet', balance: 3000),
      );
      await harness.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      await harness.container
          .read(financeCategoryNotifierProvider.notifier)
          .createCategory(
            FinanceCategory(
              id: 'qa-mobility',
              name: 'QA Mobility',
              type: FinanceCategoryType.expense,
              createdAt: _today,
              updatedAt: _today,
            ),
          );
      await harness.container
          .read(financeAccountNotifierProvider.notifier)
          .refresh();
      await _settle(tester);
      await _tap(
        tester,
        find.byTooltip('Transaction history for Payer wallet'),
      );
      expect(find.byType(FinanceTransactionsScreen), findsOneWidget);
      expect(find.text('Current balance'), findsOneWidget);
      expect(find.text('₹10.00'), findsOneWidget);

      await _tap(tester, find.byTooltip('Add transaction'));
      await _tap(tester, find.text('Add income or expense'));
      final category = find.byType(DropdownButtonFormField<String>).at(1);
      await _tap(tester, category);
      await _tap(tester, find.text('QA Mobility').last);
      await _enter(tester, 'Amount (₹)', '1.29');
      await _enter(tester, 'Note (optional)', 'Train % pass');
      await _tap(tester, find.text('Save Expense'));
      final added = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(added['account_id'], 'payer');
      expect(added['amount_paise'], 129);
      expect(find.text('Transaction saved.'), findsOneWidget);
      expect(find.text('₹8.71'), findsOneWidget);

      await _tap(tester, find.byTooltip('Edit transaction'));
      await _tap(tester, find.byType(DropdownButtonFormField<String>).first);
      await _tap(tester, find.text('Reserve wallet').last);
      await _enter(tester, 'Amount (₹)', '2.39');
      await _tap(tester, find.text('Save Expense'));
      final edited = (await harness.rows(
        FinanceSchema.transactionsTable,
      )).single;
      expect(edited['id'], added['id']);
      expect(edited['account_id'], 'reserve');
      expect(edited['amount_paise'], 239);
      expect(edited['transaction_date_ms'], added['transaction_date_ms']);
      expect(edited['created_at_ms'], added['created_at_ms']);
      expect(find.text('Transaction updated.'), findsOneWidget);
      expect(find.text('₹10.00'), findsOneWidget);
      expect(find.text('No transactions found'), findsOneWidget);

      await _tap(tester, find.byType(BackButton));
      await _tap(tester, find.byTooltip('Transactions'));
      await _enter(tester, 'Search transactions', 'TRAIN %');
      await tester.pump(const Duration(milliseconds: 350));
      await _settle(tester);
      expect(find.text('Train % pass'), findsOneWidget);
      expect(find.text('Expense · ₹2.39'), findsOneWidget);
      expect(find.text('Expense · -₹2.39'), findsOneWidget);
      final repository = harness.container.read(
        financeTransactionRepositoryProvider,
      );
      expect(await repository.getAccountBalancePaise('payer'), 1000);
      expect(await repository.getAccountBalancePaise('reserve'), 2761);

      await harness.unmount(tester);
      harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
      await tester.runAsync(() async {
        await harness.database.database;
      });
      await harness.mount(tester);
      await _tap(
        tester,
        find.byTooltip('Transaction history for Reserve wallet'),
      );
      expect(find.text('Train % pass'), findsOneWidget);
      expect(find.text('₹27.61'), findsOneWidget);
      expect(
        (await harness.rows(FinanceSchema.transactionsTable)).single,
        edited,
      );
    },
  );

  financeTest(
    'search tracks the SQLite category lifecycle alongside an existing account',
    (tester) async {
      await harness.mount(tester);
      final account = await harness.repository.createAccount(
        makeAccount('kept-account'),
      );
      await harness.container
          .read(financeCategoryInitializationProvider.notifier)
          .retry();
      await _tap(tester, find.byTooltip('Categories'));
      await _tap(tester, find.byTooltip('Search categories'));
      await _enter(tester, 'Search categories', '  ORCHARD  ');
      expect(find.text('No matching categories'), findsOneWidget);
      await _tap(tester, find.byTooltip('Add Category'));
      await _enter(tester, 'Category name', 'Orchard supply');
      await _tap(tester, find.widgetWithText(FilledButton, 'Save Category'));
      expect(find.text('1 match'), findsOneWidget);

      Future<Map<String, Object?>> custom() async => (await harness.rows(
        FinanceSchema.categoriesTable,
      )).singleWhere((row) => row['is_system'] == 0);

      Future<void> action(String name, String label) async {
        await _tap(tester, find.byTooltip('Actions for $name'));
        await _tap(tester, find.text(label));
      }

      final created = await custom();
      await action('Orchard supply', 'Edit category');
      await _enter(tester, 'Category name', 'Orchard tools');
      await _tap(tester, _save);
      await action('Orchard tools', 'Archive category');
      await _tap(tester, find.widgetWithText(FilledButton, 'Archive category'));
      expect(find.text('No matching categories'), findsOneWidget);
      expect((await custom())['is_archived'], 1);
      await _tap(tester, find.widgetWithText(TextButton, 'Archived'));
      expect(find.text('1 match'), findsOneWidget);
      await action('Orchard tools', 'Restore category');
      await _tap(tester, find.widgetWithText(FilledButton, 'Restore category'));
      expect(find.text('No matching categories'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Active'));
      await action('Orchard tools', 'Edit category');
      await _enter(tester, 'Category name', 'Orchard equipment');
      await _tap(tester, _save);
      expect(find.text('1 match'), findsOneWidget);
      final finalRow = await custom();
      expect(finalRow, containsPair('name', 'Orchard equipment'));
      expect(finalRow['id'], created['id']);
      expect(finalRow['created_at_ms'], created['created_at_ms']);
      expect(finalRow['category_type'], created['category_type']);
      expect(finalRow['is_archived'], 0);
      await _tap(tester, find.byType(BackButton));
      expect(find.byType(FinanceAccountsScreen), findsOneWidget);
      expect((await harness.accounts()).single.toMap(), account.toMap());
    },
  );

  financeTest(
    'Dashboard launches the persisted account lifecycle on the session Navigator',
    (tester) async {
      await harness.mount(tester, dashboard: true);
      expect(find.byType(DashboardScreen), findsOneWidget);
      final shortcut = find.text('Open Finance');
      await tester.scrollUntilVisible(
        shortcut,
        200,
        scrollable: find
            .descendant(
              of: find.byType(DashboardScreen),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await _tap(tester, shortcut);
      expect(find.text('No active accounts'), findsOneWidget);
      _expectSummary(0, active: 0, archived: 0);

      await _draft(tester, 'Savings reserve', 'Savings', '10000.01');
      expect(
        Navigator.of(tester.element(find.byType(AddFinanceAccountScreen))),
        same(harness.navigator.currentState),
      );
      await _tap(tester, find.widgetWithText(InkWell, 'Bank details'));
      await _enter(tester, 'Bank name (optional)', 'Test bank');
      await _enter(tester, 'Last four digits (optional)', '0042');
      await _tap(tester, _create);
      final savings = (await harness.accounts()).single;
      expect(savings.name, 'Savings reserve');
      expect(savings.type, FinanceAccountType.savings);
      expect(savings.bankName, 'Test bank');
      expect(savings.lastFourDigits, '0042');
      expect(savings.createdAt, _today.toUtc());
      expect(savings.openingBalanceDate, DateTime.utc(2026, 12, 10));
      expect(savings.openingBalancePaise, 1000001);

      await _draft(tester, 'Daily cash', 'Cash', '2000');
      await _tap(tester, _create);
      final cash = (await harness.accounts()).singleWhere(
        (account) => account.name == 'Daily cash',
      );
      expect(cash.type, FinanceAccountType.cash);
      expect(cash.openingBalancePaise, 200000);
      _expectSummary(1200001, active: 2, archived: 0);
      expect(await harness.rows(FinanceSchema.transactionsTable), isEmpty);

      await _action(tester, savings.name, 'Edit');
      expect(
        Navigator.of(tester.element(find.byType(EditFinanceAccountScreen))),
        same(harness.navigator.currentState),
      );
      await _enter(tester, _amountLabel, '15000.01');
      await _tap(tester, _save);
      _expectSummary(1700001, active: 2, archived: 0);

      await _action(tester, savings.name, 'Archive');
      _expectSummary(200000, active: 1, archived: 1);
      final beforeReopen = await harness.rows(FinanceSchema.accountsTable);
      final archived = FinanceAccount.fromMap(
        beforeReopen.singleWhere((row) => row['id'] == savings.id),
      );
      expect(
        archived.toMap(),
        savings
            .copyWith(
              openingBalancePaise: 1500001,
              isArchived: true,
              updatedAt: archived.updatedAt,
            )
            .toMap(),
      );
      expect(
        beforeReopen.singleWhere((row) => row['id'] == cash.id),
        cash.toMap(),
      );

      await harness.unmount(tester);
      harness = _FinanceHarness(DatabaseService.forUser('finance-test'));
      await tester.runAsync(() => harness.database.database);
      await harness.mount(tester);
      expect(await harness.rows(FinanceSchema.accountsTable), beforeReopen);
      _expectSummary(200000, active: 1, archived: 1);
      await _tap(tester, find.text('Archived (1)'));
      await _action(tester, savings.name, 'Restore');
      _expectSummary(1700001, active: 2, archived: 0);
      final restored = (await harness.accounts()).singleWhere(
        (account) => account.id == savings.id,
      );
      expect(
        restored.toMap(),
        archived
            .copyWith(isArchived: false, updatedAt: restored.updatedAt)
            .toMap(),
      );
      expect(await harness.rows(FinanceSchema.transactionsTable), isEmpty);
    },
  );

  financeTest(
    'archiving and restoring one persisted paise changes aggregate overflow',
    (tester) async {
      await harness.mount(tester);
      await _draft(
        tester,
        'Maximum savings',
        'Savings',
        MoneyUtils.toPlainRupees(MoneyUtils.maxAbsPaise),
      );
      await _tap(tester, _create);
      _expectSummary(MoneyUtils.maxAbsPaise, active: 1, archived: 0);
      await _draft(tester, 'One paise', 'Cash', '0.01');
      await _tap(tester, _create);
      expect(find.text('Total unavailable'), findsOneWidget);
      expect(
        find.text('The total exceeds the supported amount range.'),
        findsOneWidget,
      );
      final before = await harness.accounts();
      expect(
        before.map((account) => account.openingBalancePaise),
        unorderedEquals([MoneyUtils.maxAbsPaise, 1]),
      );

      await _action(tester, 'One paise', 'Archive');
      _expectSummary(MoneyUtils.maxAbsPaise, active: 1, archived: 1);
      await _tap(tester, find.text('Archived (1)'));
      await _action(tester, 'One paise', 'Restore');
      expect(find.text('Total unavailable'), findsOneWidget);
      final after = await harness.accounts();
      expect(
        after.map((account) => account.id),
        before.map((account) => account.id),
      );
      expect(
        after.map((account) => account.openingBalancePaise),
        before.map((account) => account.openingBalancePaise),
      );
      expect(after.where((account) => account.isArchived), isEmpty);
    },
  );

  financeTest(
    'normalized duplicate creation and edits leave SQLite rows intact',
    (tester) async {
      await harness.mount(tester);
      final original = await harness.repository.createAccount(
        makeAccount('first', name: 'Travel Fund'),
      );
      final other = await harness.repository.createAccount(
        makeAccount('second', name: 'Emergency Fund'),
      );
      await _tap(tester, find.byTooltip('Refresh accounts'));
      final before = await harness.rows(FinanceSchema.accountsTable);
      const duplicate = 'An account with this name and type already exists.';

      await _draft(tester, '  trAVEL   fund  ', 'Savings', '0.01');
      await _tap(tester, _create);
      expect(find.text(duplicate), findsOneWidget);
      expect(await harness.rows(FinanceSchema.accountsTable), before);
      await _enter(tester, _nameLabel, 'Holiday Fund');
      await _tap(tester, _create);
      expect(
        (await harness.accounts())
            .singleWhere((account) => account.name == 'Holiday Fund')
            .openingBalancePaise,
        1,
      );

      await _action(tester, other.name, 'Edit');
      await _enter(tester, _nameLabel, ' TRAVEL   FUND ');
      final beforeEdit = await harness.rows(FinanceSchema.accountsTable);
      await _tap(tester, _save);
      expect(find.text(duplicate), findsOneWidget);
      expect(await harness.rows(FinanceSchema.accountsTable), beforeEdit);
      expect(await harness.repository.getAccountById(original.id), isNotNull);
    },
  );

  financeTest(
    'a future opening date is rejected by the form and SQLite repository',
    (tester) async {
      await harness.mount(tester);
      await _draft(tester, 'Yesterday savings', 'Savings', '1.23');
      harness.now = DateTime(2026, 12, 9, 23, 50);
      await _tap(tester, _create);
      expect(
        find.text('Opening balance date cannot be in the future.'),
        findsOneWidget,
      );
      expect(await harness.accounts(), isEmpty);

      final notifier = harness.container.read(
        financeAccountNotifierProvider.notifier,
      );
      await expectLater(
        notifier.createAccount(
          makeAccount(
            'future',
          ).copyWith(openingBalanceDate: DateTime.utc(2026, 12, 10)),
        ),
        throwsA(FinanceAccountValidationError.futureOpeningBalanceDate),
      );
      expect(await harness.accounts(), isEmpty);
      expect(
        _textField(tester, _nameLabel).controller!.text,
        'Yesterday savings',
      );
      await _tap(tester, _dateButton());
      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.lastDate, DateTime(2026, 12, 9));
      await _tap(tester, find.text('OK'));
      await _tap(tester, _create);
      final saved = (await harness.accounts()).single;
      expect(saved.openingBalanceDate, DateTime.utc(2026, 12, 9));
      expect(saved.openingBalancePaise, 123);
    },
  );

  financeTest(
    'a transfer arriving during Edit protects both opening fields and transaction references',
    (tester) async {
      await harness.mount(tester);
      final source = await harness.repository.createAccount(
        makeAccount('source', name: 'Source savings'),
      );
      final destination = await harness.repository.createAccount(
        makeAccount('destination', name: 'Destination savings'),
      );
      await _tap(tester, find.byTooltip('Refresh accounts'));
      await _action(tester, destination.name, 'Edit');
      expect(_textField(tester, _amountLabel).enabled, isTrue);
      expect(tester.widget<TextButton>(_dateButton()).onPressed, isNotNull);
      await _enter(tester, _nameLabel, 'Renamed destination');
      await _enter(tester, _amountLabel, '123.45');
      await harness.database.runOperation(
        (db) =>
            insertTransfer(db, source: source.id, destination: destination.id),
      );
      final history = await harness.rows(FinanceSchema.transactionsTable);
      final before = await harness.rows(FinanceSchema.accountsTable);
      await _tap(tester, _save);
      expect(find.text('Opening balance protected'), findsOneWidget);
      expect(_textField(tester, _amountLabel).enabled, isFalse);
      expect(tester.widget<TextButton>(_dateButton()).onPressed, isNull);
      expect(_textField(tester, _amountLabel).controller!.text, '123.45');
      expect(await harness.rows(FinanceSchema.accountsTable), before);

      await _tap(
        tester,
        find.widgetWithText(TextButton, 'Use saved opening details'),
      );
      await _tap(tester, _save);
      final changed = (await harness.accounts()).singleWhere(
        (account) => account.id == destination.id,
      );
      expect(changed.name, 'Renamed destination');
      expect(changed.openingBalancePaise, destination.openingBalancePaise);
      expect(changed.openingBalanceDate, destination.openingBalanceDate);
      await _action(tester, source.name, 'Edit');
      expect(_textField(tester, _amountLabel).enabled, isFalse);
      expect(tester.widget<TextButton>(_dateButton()).onPressed, isNull);
      harness.navigator.currentState!.pop();
      await _settle(tester);

      await _action(tester, changed.name, 'Archive');
      await _tap(tester, find.text('Archived (1)'));
      await _action(tester, changed.name, 'Restore');
      expect(await harness.rows(FinanceSchema.transactionsTable), history);
      expect(history.single['account_id'], source.id);
      expect(history.single['destination_account_id'], destination.id);
    },
  );

  financeTest(
    'a real concurrent write rejects the stale draft until confirmed reload',
    (tester) async {
      await harness.mount(tester);
      final original = await harness.repository.createAccount(
        makeAccount('reserve', name: 'Original reserve'),
      );
      await _tap(tester, find.byTooltip('Refresh accounts'));
      await _action(tester, original.name, 'Edit');
      await _enter(tester, _nameLabel, 'Unsaved draft');
      final latest = await harness.repository.updateAccount(
        original.copyWith(name: 'Concurrent edit', openingBalancePaise: 123456),
      );
      await _tap(tester, _save);
      expect(find.text('Account changed'), findsOneWidget);
      expect(_textField(tester, _nameLabel).controller!.text, 'Unsaved draft');
      expect(await harness.rows(FinanceSchema.accountsTable), [latest.toMap()]);

      final reload = find.widgetWithText(TextButton, 'Reload account');
      await _tap(tester, reload);
      expect(find.text('Reload account?'), findsOneWidget);
      await _tap(tester, find.widgetWithText(TextButton, 'Keep editing'));
      expect(_textField(tester, _nameLabel).controller!.text, 'Unsaved draft');
      await _tap(tester, reload);
      await _tap(
        tester,
        find.widgetWithText(FilledButton, 'Discard and reload'),
      );
      expect(_textField(tester, _nameLabel).controller!.text, latest.name);
      expect(_textField(tester, _amountLabel).controller!.text, '1234.56');
      await _enter(tester, _nameLabel, 'Recovered reserve');
      await _tap(tester, _save);
      final recovered = (await harness.accounts()).single;
      expect(
        recovered.toMap(),
        latest
            .copyWith(name: 'Recovered reserve', updatedAt: recovered.updatedAt)
            .toMap(),
      );
      _expectSummary(123456, active: 1, archived: 0);
    },
  );

  financeTest(
    'committed creates and archives stay visible after failed refresh and recover on retry',
    (tester) async {
      final repository = _ReadFailureRepository(
        databaseService: harness.database,
        clock: () => harness.now,
      );
      await harness.mount(tester, repository: repository);
      await _draft(tester, 'Offline cash', 'Cash', '-20.01');
      repository.failNextRead = true;
      await _tap(tester, _create);

      final error = find.text('Unable to refresh accounts.');
      expect(error, findsOneWidget);
      expect(find.byType(AddFinanceAccountScreen), findsNothing);
      expect(find.text('Offline cash'), findsOneWidget);
      _expectSummary(-2001, active: 1, archived: 0);
      final saved = (await harness.accounts()).single;
      expect(saved.openingBalancePaise, -2001);
      await _tap(tester, find.widgetWithText(TextButton, 'Retry'));
      expect(error, findsNothing);
      expect(await harness.rows(FinanceSchema.accountsTable), [saved.toMap()]);

      repository.failNextRead = true;
      await _action(tester, saved.name, 'Archive');
      expect(error, findsOneWidget);
      _expectSummary(0, active: 0, archived: 1);
      final archived = (await harness.accounts()).single;
      expect(
        archived.toMap(),
        saved.copyWith(isArchived: true, updatedAt: archived.updatedAt).toMap(),
      );
      await _tap(tester, find.widgetWithText(TextButton, 'Retry'));
      expect(error, findsNothing);
      await _tap(tester, find.text('Archived (1)'));
      expect(find.text(saved.name), findsOneWidget);
      expect(await harness.rows(FinanceSchema.accountsTable), [
        archived.toMap(),
      ]);
      expect(repository.failures, 2);
    },
  );
}
