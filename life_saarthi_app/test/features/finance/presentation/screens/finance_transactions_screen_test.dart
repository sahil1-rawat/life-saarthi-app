import 'dart:async';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_figures_provider.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transactions_screen.dart';
import 'package:life_saarthi_app/features/finance/utils/finance_date_utils.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

final _date = DateTime(2026, 12, 12);

const _longAccount = 'Household savings account with a long descriptive name';
const _longCategory = 'Groceries and essential supplies for the household';

FinanceAccount _account(String id, {bool archived = false, String? name}) =>
    FinanceAccount(
      id: id,
      name: name ?? (archived ? 'Old wallet' : 'Wallet'),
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
  String? name,
}) => FinanceCategory(
  id: id,
  name: name ?? id,
  type: type,
  createdAt: _date,
  updatedAt: _date,
  isArchived: archived,
);

class _Accounts extends Fake implements FinanceAccountRepository {
  _Accounts({required this.longLabels, required this.transferReady});

  final bool longLabels;
  final bool transferReady;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [
    _account('cash', name: longLabels ? _longAccount : null),
    if (transferReady) _account('reserve', name: 'Reserve'),
    _account('old', archived: true),
  ];
}

class _Categories extends Fake implements FinanceCategoryRepository {
  _Categories({required this.longLabels});

  final bool longLabels;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [
    _category(
      'Groceries',
      FinanceCategoryType.expense,
      name: longLabels ? _longCategory : null,
    ),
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
  bool transferReady = false;

  @override
  FinanceTransaction newTransferDraft({
    required String fromAccountId,
    required String toAccountId,
    required int amountPaise,
    required DateTime transactionDate,
    String? note,
  }) => FinanceTransaction(
    id: 'stable-transfer',
    accountId: fromAccountId,
    destinationAccountId: toAccountId,
    type: FinanceTransactionType.transfer,
    amountPaise: amountPaise,
    transactionDate: transactionDate,
    note: note,
    createdAt: _date,
    updatedAt: _date,
  );

  @override
  Future<FinanceTransaction> createTransfer(FinanceTransaction draft) =>
      createTransaction(draft);

  @override
  Future<FinanceTransaction> updateTransfer(FinanceTransaction draft) =>
      updateTransaction(draft);

  @override
  Future<FinanceTransaction?> getTransferById(String id) =>
      getTransactionById(id);

  final requestedAccountIds = <String?>[];
  List<FinanceTransaction> entries = [];
  bool failHistory = false;
  final balanceReads = <String>[];
  Completer<void>? balanceGate;
  int balance = -722;
  FinanceTransactionError? balanceError;
  int summaryReads = 0;
  bool failHistoryAfterSave = false;
  bool failTrash = false;
  bool failRefreshAfterRestore = false;
  final trashed = <FinanceTransaction>[];
  final deletedVersions = <DateTime>[];
  final restoredVersions = <DateTime>[];
  Completer<void>? deleteGate;

  @override
  Future<FinanceTransaction> deleteTransaction(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    deletedVersions.add(expectedUpdatedAt);
    await deleteGate?.future;
    if (referenced) {
      throw const FinanceTransactionError(FinanceTransactionIssue.referenced);
    }
    final item = entries.singleWhere((entry) => entry.id == id);
    final result = FinanceTransaction.fromMap({
      ...item.toMap(),
      'deleted_at_ms': _date.millisecondsSinceEpoch,
      'updated_at_ms': item.updatedAt.millisecondsSinceEpoch + 1,
    });
    entries.remove(item);
    trashed.add(result);
    return result;
  }

  @override
  Future<FinanceTransactionPage> getDeletedHistory({
    FinanceTransactionCursor? after,
    int limit = 50,
  }) async {
    if (failTrash) throw StateError('fixture unavailable');
    return _Page(trashed.toList());
  }

  @override
  Future<FinanceTransaction> restoreTransaction(
    String id, {
    required DateTime expectedUpdatedAt,
  }) async {
    restoredVersions.add(expectedUpdatedAt);
    final item = trashed.singleWhere((entry) => entry.id == id);
    if (FinanceDateUtils.isAfterLocalToday(
      item.transactionDate.toLocal(),
      _date,
    )) {
      throw const FinanceTransactionError(FinanceTransactionIssue.futureDate);
    }
    final result = FinanceTransaction.fromMap({
      ...item.toMap(),
      'deleted_at_ms': null,
      'updated_at_ms': item.updatedAt.millisecondsSinceEpoch + 1,
    });
    trashed.remove(item);
    entries.add(result);
    if (failRefreshAfterRestore) failTrash = true;
    return result;
  }

  @override
  Future<int> getAccountBalancePaise(String accountId) async {
    balanceReads.add(accountId);
    if (balanceGate != null) await balanceGate!.future;
    if (balanceError case final error?) throw error;
    return balance;
  }

  @override
  Future<FinanceTransactionTotals> getSummary({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
  }) async {
    summaryReads++;
    if (totalsGate != null) await totalsGate!.future;
    return (incomePaise: null, expensePaise: 275);
  }

  Completer<void>? totalsGate;
  final searches = <String>[];
  final searchRequests = <String, Completer<FinanceTransactionPage>>{};

  final edits = <FinanceTransaction>[];
  bool referenced = false;
  bool staleEdit = false;

  @override
  Future<bool> hasHistoricalDependents(String id) async {
    await referenceGate?.future;
    return referenced;
  }

  Completer<void>? referenceGate;

  @override
  Future<FinanceTransaction?> getTransactionById(String id) async =>
      entries.where((row) => row.id == id).firstOrNull;

  @override
  Future<FinanceTransaction> updateTransaction(FinanceTransaction draft) async {
    edits.add(draft);
    if (staleEdit) {
      staleEdit = false;
      throw const FinanceTransactionError(FinanceTransactionIssue.stale);
    }
    entries = [
      for (final row in entries)
        if (row.id == draft.id) draft else row,
    ];
    return draft;
  }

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
    if (failHistoryAfterSave) failHistory = true;
    return draft;
  }

  @override
  Future<FinanceTransactionPage> getHistory({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
    FinanceTransactionCursor? after,
    int limit = 50,
    bool includeTransfers = false,
  }) async {
    requestedAccountIds.add(accountId);
    searches.add(search ?? '');
    final pending = searchRequests[search];
    if (pending != null) return pending.future;
    if (failHistory) throw StateError('fixture unavailable');
    return _Page(
      entries
          .where(
            (row) =>
                (type == null || row.type == type) &&
                (accountId == null ||
                    row.accountId == accountId ||
                    (includeTransfers &&
                        row.destinationAccountId == accountId)),
          )
          .toList(),
    );
  }
}

Future<void> _openOrdinary(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add transaction'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add income or expense'));
  await tester.pumpAndSettle();
}

Future<void> _mount(
  WidgetTester tester,
  _Transactions fixture,
  Widget home, {
  ThemeData? theme,
  double textScale = 1,
  bool longLabels = false,
}) => tester.pumpWidget(
  ProviderScope(
    key: ValueKey(fixture),
    overrides: [
      financeAccountRepositoryProvider.overrideWithValue(
        _Accounts(longLabels: longLabels, transferReady: fixture.transferReady),
      ),
      financeCategoryRepositoryProvider.overrideWithValue(
        _Categories(longLabels: longLabels),
      ),
      financeTransactionRepositoryProvider.overrideWithValue(fixture),
      financeTransactionClockProvider.overrideWithValue(() => _date),
    ],
    child: MaterialApp(
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    ),
  ),
);

void main() {
  testWidgets(
    'delete confirms once and committed recovery retries only the read',
    (tester) async {
      final original = FinanceTransaction(
        id: 'trash-row',
        accountId: 'cash',
        categoryId: 'Groceries',
        type: FinanceTransactionType.expense,
        amountPaise: 300,
        transactionDate: _date,
        createdAt: _date,
        updatedAt: _date,
        note: 'Keep this original note',
      );
      final repo = _Transactions()
        ..entries = [original]
        ..deleteGate = Completer<void>()
        ..failRefreshAfterRestore = true;
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(repo.deletedVersions, isEmpty);
      await tester.tap(find.byTooltip('Delete transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(repo.deletedVersions, [original.updatedAt]);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton &&
                    widget.tooltip == 'Delete transaction',
              ),
            )
            .onPressed,
        isNull,
      );
      repo.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Moved to Recently Deleted.'), findsOneWidget);
      expect(find.text('Keep this original note'), findsNothing);
      await tester.tap(find.byTooltip('Recently Deleted'));
      await tester.pumpAndSettle();
      expect(find.text('All accounts'), findsOneWidget);
      expect(find.text('Keep this original note'), findsOneWidget);
      final deletedVersion = repo.trashed.single.updatedAt;
      final heading = find.text('All accounts');
      final beforeRestore = tester.getRect(heading);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Transaction restored.'), findsOneWidget);
      expect(tester.getRect(heading), beforeRestore);
      expect(find.text('Could not load Recently Deleted.'), findsOneWidget);
      repo.failTrash = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('No deleted transactions.'), findsOneWidget);
      expect(repo.restoredVersions, [deletedVersion]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Keep this original note'), findsOneWidget);
      expect(repo.entries.single.id, original.id);
    },
  );

  testWidgets(
    'legacy future deletions warn before confirmation on a narrow screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final future = DateTime(2027, 1, 15);
      final repo = _Transactions()
        ..entries = [
          FinanceTransaction(
            id: 'previously-future',
            accountId: 'cash',
            categoryId: 'Groceries',
            type: FinanceTransactionType.expense,
            amountPaise: 300,
            transactionDate: future,
            createdAt: _date,
            updatedAt: _date,
          ),
        ];
      await _mount(
        tester,
        repo,
        const FinanceTransactionsScreen(),
        theme: ThemeData.dark(),
        textScale: 2,
        longLabels: true,
      );
      await tester.pumpAndSettle();
      final delete = find.byTooltip('Delete transaction');
      await tester.dragUntilVisible(
        delete,
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('on or after its recorded date'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      expect(repo.deletedVersions, isEmpty);
    },
  );
  for (final (width, height, scale, mode) in [
    (360.0, 680.0, 1.0, Brightness.light),
    (390.0, 650.0, 2.0, Brightness.dark),
    (430.0, 730.0, 2.0, Brightness.light),
    (900.0, 640.0, 2.0, Brightness.dark),
    (680.0, 340.0, 2.0, Brightness.dark),
  ]) {
    testWidgets(
      'advanced filters remain operable at $width×$height with $scale× text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, height);
        tester.view.padding = const FakeViewPadding(
          top: 24,
          left: 12,
          bottom: 24,
        );
        tester.view.viewPadding = const FakeViewPadding(
          top: 24,
          left: 12,
          bottom: 24,
        );
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        final repo = _Transactions();
        await _mount(
          tester,
          repo,
          const FinanceTransactionsScreen(),
          theme: mode == Brightness.dark ? ThemeData.dark() : ThemeData.light(),
          textScale: scale,
          longLabels: true,
        );
        await tester.pumpAndSettle();
        final filters = find.widgetWithText(OutlinedButton, 'Filters');
        await tester.ensureVisible(filters);
        await tester.pumpAndSettle();
        await tester.tap(filters);
        await tester.pumpAndSettle();
        final apply = find.text('Apply filters');
        await tester.ensureVisible(apply);
        await tester.pumpAndSettle();
        final bounds = tester.getRect(apply);
        expect(bounds.left, greaterThanOrEqualTo(12));
        expect(bounds.right, lessThanOrEqualTo(width));
        expect(bounds.bottom, lessThanOrEqualTo(height - 24));
        await tester.tap(apply);
        await tester.pumpAndSettle();
        expect(apply, findsNothing);
        expect(repo.requestedAccountIds, [null]);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('legacy future entry permits notes and clamps date correction', (
    tester,
  ) async {
    final future = _date.add(const Duration(days: 2, hours: 12));
    final repo = _Transactions()
      ..entries = [
        FinanceTransaction(
          id: 'legacy-date',
          accountId: 'cash',
          categoryId: 'Groceries',
          type: FinanceTransactionType.expense,
          amountPaise: 129,
          transactionDate: future,
          createdAt: _date,
          updatedAt: _date,
        ),
      ];
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();
    final edit = find.byTooltip('Edit transaction');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final date = find.textContaining('Transaction date');
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    final picker = find.byType(DatePickerDialog);
    final dialog = tester.widget<DatePickerDialog>(picker);
    expect(dialog.firstDate, _date);
    expect(dialog.lastDate, _date);
    expect(dialog.initialDate, _date);
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
    final typed = find.descendant(of: picker, matching: find.byType(TextField));
    await tester.enterText(typed, '12/14/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
      find.text('Choose a day between the opening date and today.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
    final note = find.widgetWithText(TextFormField, 'Note (optional)');
    final save = find.text('Save Expense');
    await tester.enterText(amount, '2.29');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(
      find.text('Choose a transaction date on or before today.'),
      findsOneWidget,
    );
    expect(repo.edits, isEmpty);
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '1.29');
    await tester.ensureVisible(note);
    await tester.enterText(note, 'Keep the original instant');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.edits.single.note, 'Keep the original instant');
    expect(repo.edits.single.transactionDate, future.toUtc());
  });

  testWidgets('history range uses today for calendar and manual input', (
    tester,
  ) async {
    final repo = _Transactions();
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('All dates').last);
    await tester.tap(find.text('All dates').last);
    await tester.pumpAndSettle();
    final picker = find.byType(DateRangePickerDialog);
    final dialog = tester.widget<DateRangePickerDialog>(picker);
    expect(dialog.lastDate, DateTime(2026, 12, 12));
    expect(
      Theme.of(tester.element(picker)).inputDecorationTheme.errorMaxLines,
      3,
    );
    expect(dialog.currentDate, dialog.lastDate);
    await tester.tap(find.text('5').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').first, warnIfMissed: false);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(TextButton, 'Save');
    expect(tester.widget<TextButton>(save).onPressed, isNull);
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final fields = find.descendant(
      of: picker,
      matching: find.byType(EditableText),
    );
    await tester.enterText(fields.first, '12/01/2026');
    await tester.enterText(fields.last, '12/31/2026');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Choose today or earlier.'), findsOneWidget);
    expect(picker, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('All dates'), findsWidgets);
    expect(repo.searches, ['']);
  });
  testWidgets('advanced filters stage changes and apply or clear them once', (
    tester,
  ) async {
    final repo = _Transactions();
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();
    final filters = find.widgetWithText(OutlinedButton, 'Filters');
    final reads = repo.requestedAccountIds.length;
    await tester.tap(filters);
    await tester.pumpAndSettle();
    final select = find.byType(DropdownButton<String?>).first;
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wallet').last);
    await tester.pumpAndSettle();
    expect(repo.requestedAccountIds, hasLength(reads));
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear account filter'), findsOneWidget);
    expect(repo.requestedAccountIds, hasLength(reads + 1));
    await tester.tap(find.byTooltip('Clear account filter'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear account filter'), findsNothing);
    await tester.tap(filters);
    await tester.pumpAndSettle();
    expect(find.text('Advanced filters'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(repo.requestedAccountIds, hasLength(reads + 2));
  });

  for (final (theme, size) in [
    (ThemeData.light(), const Size(320, 540)),
    (ThemeData.dark(), const Size(680, 360)),
  ]) {
    testWidgets(
      'transfer form is reachable at 2× in ${theme.brightness.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = size;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = _Transactions()..transferReady = true;
        await _mount(
          tester,
          repo,
          const FinanceTransactionsScreen(accountId: 'cash'),
          theme: theme,
          textScale: 2,
          longLabels: true,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Add transaction'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Transfer money'));
        await tester.pumpAndSettle();
        expect(find.text(_longAccount), findsOneWidget);
        final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
        await tester.ensureVisible(amount);
        await tester.enterText(amount, '1.29');
        tester.view.viewInsets = const FakeViewPadding(bottom: 115);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        final save = find.text('Save Transfer');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        expect(tester.getBottomRight(save).dy, lessThan(size.height - 115));
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.text('Choose an active account.'), findsOneWidget);
        expect(repo.saves, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'stale transfer edit needs reload and swap preserves the recorded instant',
    (tester) async {
      final repo = _Transactions()
        ..transferReady = true
        ..staleEdit = true;
      final original = repo.newTransferDraft(
        fromAccountId: 'cash',
        toAccountId: 'reserve',
        amountPaise: 129,
        transactionDate: DateTime(2026, 12, 12, 13, 45, 8, 325),
      );
      repo.entries = [original];
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      final edit = find.byTooltip('Edit transfer');
      await tester.ensureVisible(edit);
      final referenceGate = repo.referenceGate = Completer<void>();
      await tester.tap(edit);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final noteField = find.widgetWithText(TextFormField, 'Note (optional)');
      final beforeCheck = tester.getRect(noteField);
      expect(find.byType(LinearProgressIndicator), findsWidgets);
      referenceGate.complete();
      await tester.pumpAndSettle();
      expect(tester.getRect(noteField), beforeCheck);

      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
      await tester.enterText(amount, '4.25');
      await tester.pumpAndSettle();
      expect(find.text('From · -₹10.18'), findsOneWidget);
      expect(find.text('To · -₹4.26'), findsOneWidget);
      expect(repo.balanceReads, unorderedEquals(['cash', 'reserve']));
      final save = find.text('Save Transfer');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('4.25'), findsOneWidget);
      final reload = find.text('Reload transfer');
      await tester.ensureVisible(reload);
      await tester.tap(reload);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard and reload'));
      await tester.pumpAndSettle();
      expect(find.text('1.29'), findsOneWidget);
      final swap = find.text('Swap accounts');
      await tester.ensureVisible(swap);
      await tester.tap(swap);
      await tester.pumpAndSettle();
      expect(find.text('From · -₹9.80'), findsOneWidget);
      expect(find.text('To · -₹4.64'), findsOneWidget);
      expect(repo.balanceReads, unorderedEquals(['cash', 'reserve']));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.edits.last.accountId, 'reserve');
      expect(repo.edits.last.destinationAccountId, 'cash');
      expect(repo.edits.last.transactionDate, original.transactionDate);
      expect(repo.edits.last.id, original.id);
    },
  );

  testWidgets(
    'archived transfer note edit avoids refreshing the account balance',
    (tester) async {
      final repo = _Transactions();
      final original = repo.newTransferDraft(
        fromAccountId: 'cash',
        toAccountId: 'old',
        amountPaise: 129,
        transactionDate: _date,
      );
      repo.entries = [original];
      await _mount(
        tester,
        repo,
        const FinanceTransactionsScreen(accountId: 'cash'),
      );
      await tester.pumpAndSettle();
      expect(repo.balanceReads, ['cash']);
      final edit = find.byTooltip('Edit transfer');
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(
        find.text('Only the note can be changed for this transfer.'),
        findsOneWidget,
      );
      final note = find.widgetWithText(TextFormField, 'Note (optional)');
      await tester.enterText(note, 'updated note');
      await tester.pump();
      final save = find.text('Save note only');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.edits.single.toMap(), {
        ...original.toMap(),
        'note': 'updated note',
      });
      expect(repo.balanceReads, ['cash']);
    },
  );

  testWidgets('transfer form prefills source and retries one stable draft', (
    tester,
  ) async {
    final repo = _Transactions()
      ..transferReady = true
      ..failSave = true;
    await _mount(
      tester,
      repo,
      const FinanceTransactionsScreen(accountId: 'cash'),
    );
    await tester.pumpAndSettle();
    final search = find.widgetWithText(TextField, 'Search transactions');
    final beforeSave = tester.getRect(search);
    await tester.tap(find.byTooltip('Add transaction'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transfer money'));
    await tester.pumpAndSettle();
    expect(find.text('Wallet'), findsOneWidget);
    final picker = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reserve').last);
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
    final save = find.text('Save Transfer');
    await tester.enterText(amount, '1.291');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saves, isEmpty);
    await tester.enterText(amount, '1.29');
    await tester.pumpAndSettle();
    expect(find.text('From · -₹8.51'), findsOneWidget);
    final estimate = find.text('From · -₹8.51');
    final beforeRefresh = tester.getRect(estimate);
    final gate = repo.balanceGate = Completer<void>();
    ProviderScope.containerOf(
      tester.element(estimate),
      listen: false,
    ).invalidate(financeCurrentBalanceProvider('cash'));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(estimate), beforeRefresh);
    expect(find.bySemanticsLabel('Loading transfer balances'), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('To · -₹5.93'), findsOneWidget);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('1.29'), findsOneWidget);
    expect(
      find.text('Unable to save the transfer. Try again.'),
      findsOneWidget,
    );
    repo.failSave = false;
    repo.failHistoryAfterSave = true;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saves.map((row) => row.id), [
      'stable-transfer',
      'stable-transfer',
    ]);
    expect(repo.entries.single.amountPaise, 129);
    expect(find.text('Transfer saved.'), findsOneWidget);
    expect(tester.getRect(search), beforeSave);
    expect(find.text('Unable to load transactions.'), findsOneWidget);
    repo.failHistory = false;
    final retry = find.text('Retry');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(repo.saves, hasLength(2));
    expect(find.text('Sent · -₹1.29'), findsOneWidget);
  });

  testWidgets(
    'transfer form explains when a second active account is unavailable',
    (tester) async {
      await _mount(tester, _Transactions(), const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add transaction'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transfer money'));
      await tester.pumpAndSettle();
      expect(
        find.text('Two active accounts are required to transfer money.'),
        findsOneWidget,
      );
      final button = find.widgetWithText(FilledButton, 'Save Transfer');
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
    },
  );

  testWidgets(
    'session replacement cancels queued search and discards late history',
    (tester) async {
      final first = _Transactions();
      final stalled = Completer<FinanceTransactionPage>();
      first.searchRequests['private'] = stalled;
      await _mount(tester, first, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search transactions');
      await tester.enterText(search, 'private');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      expect(first.searches, ['', 'private']);
      await tester.enterText(search, 'queued');
      final other = _Transactions();
      await _mount(tester, other, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      stalled.complete(
        _Page([
          FinanceTransaction(
            id: 'previous',
            accountId: 'cash',
            categoryId: 'Groceries',
            type: FinanceTransactionType.expense,
            amountPaise: 100,
            transactionDate: _date,
            createdAt: _date,
            updatedAt: _date,
            note: 'Prior account note',
          ),
        ]),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Prior account note'), findsNothing);
      expect(find.text('No transactions found'), findsOneWidget);
      expect(first.searches, ['', 'private']);
      expect(other.searches, ['']);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (theme, width, height) in [
    (ThemeData.light(), 320.0, 540.0),
    (ThemeData.dark(), 680.0, 360.0),
  ]) {
    testWidgets(
      'transaction entry stays reachable at $width×$height at 2× in ${theme.brightness.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, height);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repo = _Transactions();
        await _mount(
          tester,
          repo,
          const FinanceTransactionsScreen(accountId: 'cash'),
          theme: theme,
          textScale: 2,
          longLabels: true,
        );
        await tester.pumpAndSettle();
        await _openOrdinary(tester);
        expect(find.text(_longAccount), findsOneWidget);
        final category = find.byType(DropdownButtonFormField<String>).at(1);
        final amount = find.widgetWithText(TextFormField, 'Amount (₹)');
        expect(
          tester.getTopLeft(amount).dy,
          lessThan(tester.getTopLeft(category).dy),
        );
        await tester.ensureVisible(category);
        await tester.tap(category);
        await tester.pumpAndSettle();
        expect(find.text(_longCategory), findsWidgets);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(_longCategory), findsNothing);
        await tester.ensureVisible(amount);
        await tester.enterText(amount, '12.34');
        tester.view.viewInsets = const FakeViewPadding(bottom: 120);
        addTearDown(tester.view.resetViewInsets);
        await tester.pumpAndSettle();
        final save = find.text('Save Expense');
        await tester.ensureVisible(save);
        await tester.pumpAndSettle();
        expect(tester.getBottomRight(save).dy, lessThan(height - 120));
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(find.text('Choose an eligible category.'), findsOneWidget);
        expect(repo.saves, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'period totals and current balance have separate errors and reads',
    (tester) async {
      final repo = _Transactions()
        ..balanceError = const FinanceTransactionError(
          FinanceTransactionIssue.balanceUnavailable,
        );
      await _mount(
        tester,
        repo,
        const FinanceTransactionsScreen(accountId: 'cash'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Current balance unavailable for this account.'),
        findsOneWidget,
      );
      expect(find.text('Income · Outside supported range'), findsOneWidget);
      expect(find.text('Expense · ₹2.75'), findsOneWidget);
      expect(repo.balanceReads, ['cash']);
      expect(repo.summaryReads, 1);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Income'));
      await tester.pumpAndSettle();
      expect(repo.balanceReads, ['cash']);
      expect(repo.summaryReads, 2);
      repo.balanceError = null;
      final retry = find.text('Retry balance');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text('-₹7.22'), findsOneWidget);
      expect(repo.balanceReads, ['cash', 'cash']);
      expect(repo.summaryReads, 2);
    },
  );

  for (final (width, scale) in [(490.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
      'physical filter frames stay pinned at $width with overlapping reads',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final repo = _Transactions()
          ..entries = [
            FinanceTransaction(
              id: 'recent',
              accountId: 'cash',
              categoryId: 'Groceries',
              type: FinanceTransactionType.income,
              amountPaise: 122,
              note: 'Latest result',
              transactionDate: _date,
              createdAt: _date,
              updatedAt: _date,
            ),
          ];
        await _mount(
          tester,
          repo,
          const FinanceTransactionsScreen(),
          theme: scale == 2 ? ThemeData.dark() : ThemeData.light(),
          textScale: scale,
        );
        await tester.pumpAndSettle();
        Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
        final controls = [
          chip('All types'),
          chip('Income'),
          chip('Expense'),
          chip('Transfer'),
          find.text('Filters'),
          find.textContaining('Expense · ₹2.75'),
          find.text('Latest result'),
        ];
        final before = controls.map(tester.getRect).toList();
        final old = repo.searchRequests[''] =
            Completer<FinanceTransactionPage>();
        final gate = repo.totalsGate = Completer<void>();
        Future<void> select(String name) async {
          await tester.tap(chip(name));
          for (final ms in [0, 16, 32, 48, 16]) {
            await tester.pump(Duration(milliseconds: ms));
            expect(
              controls.map(tester.getRect).toList(),
              before,
              reason: '$name after $ms ms',
            );
          }
          expect(tester.widget<ChoiceChip>(chip(name)).selected, isTrue);
        }

        await select('Income');
        expect(find.textContaining('showing previous results'), findsOneWidget);
        repo.searchRequests.remove('');
        repo.totalsGate = null;
        await select('All types');
        old.complete(_Page([]));
        gate.complete();
        await tester.pumpAndSettle();
        expect(controls.map(tester.getRect).toList(), before);
        expect(find.textContaining('showing previous results'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('PF04 pending history and totals preserve row bounds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Transactions()
      ..entries = [
        FinanceTransaction(
          id: 'recent',
          accountId: 'cash',
          categoryId: 'Groceries',
          type: FinanceTransactionType.expense,
          amountPaise: 122,
          note: 'Latest result',
          transactionDate: _date,
          createdAt: _date,
          updatedAt: _date,
        ),
      ];
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();
    final row = find.text('Latest result');
    final before = tester.getRect(row);
    final amount = find.textContaining('Expense · -₹1.22');
    expect(tester.getBottomRight(amount).dy, lessThanOrEqualTo(before.top));
    expect(tester.widget<Text>(amount).style!.fontWeight, FontWeight.w800);
    final page = repo.searchRequests['first'] =
        Completer<FinanceTransactionPage>();
    final totals = repo.totalsGate = Completer<void>();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search transactions'),
      'first',
    );
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pump();
    expect(find.text('Previous totals'), findsOneWidget);
    expect(find.textContaining('showing previous results'), findsOneWidget);
    expect(tester.getRect(row), before);
    totals.complete();
    page.complete(_Page(repo.entries));
    await tester.pumpAndSettle();
    expect(tester.getRect(row), before);
    expect(find.text('Previous totals'), findsNothing);
  });
  testWidgets(
    'search debounces and an out-of-order request cannot replace newer results',
    (tester) async {
      final repo = _Transactions();
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search transactions');
      final earlier = Completer<FinanceTransactionPage>();
      final later = Completer<FinanceTransactionPage>();
      repo.searchRequests['first'] = earlier;
      repo.searchRequests['second'] = later;
      await tester.enterText(search, 'f');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(search, 'first');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      expect(repo.searches, ['', 'first']);
      await tester.enterText(search, 'second');
      await tester.pump(const Duration(milliseconds: 310));
      await tester.pump();
      final recent = FinanceTransaction(
        id: 'recent',
        accountId: 'cash',
        categoryId: 'Groceries',
        type: FinanceTransactionType.expense,
        amountPaise: 122,
        note: 'Latest result',
        transactionDate: _date,
        createdAt: _date,
        updatedAt: _date,
      );
      later.complete(_Page([recent]));
      await tester.pumpAndSettle();
      expect(find.text('Latest result'), findsOneWidget);
      earlier.complete(_Page([]));
      await tester.pumpAndSettle();
      expect(find.text('Latest result'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(repo.searches, ['', 'first', 'second', '']);
      expect(find.text('No transactions found'), findsOneWidget);
    },
  );

  testWidgets(
    'Edit skips a reverted draft and preserves the exact transaction instant',
    (tester) async {
      final original = FinanceTransaction(
        id: 'tx',
        accountId: 'cash',
        categoryId: 'Groceries',
        type: FinanceTransactionType.expense,
        amountPaise: 125,
        note: 'Before',
        transactionDate: DateTime(2026, 12, 12, 22, 10, 2, 345),
        createdAt: _date,
        updatedAt: _date,
      );
      final repo = _Transactions()..entries = [original];
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit transaction'));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextFormField, 'Amount (₹)');
      final save = find.text('Save Expense');
      await tester.enterText(field, '7.50');
      await tester.enterText(field, '1.25');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.edits, isEmpty);
      expect(find.text('Edit transaction'), findsNothing);

      await tester.tap(find.byTooltip('Edit transaction'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '2.15');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final changed = repo.edits.single;
      expect(changed.amountPaise, 215);
      expect(changed.id, original.id);
      expect(changed.createdAt, original.createdAt);
      expect(changed.updatedAt, original.updatedAt);
      expect(changed.transactionDate, original.transactionDate);
    },
  );

  testWidgets('stale Edit keeps the draft until the user confirms reload', (
    tester,
  ) async {
    const id = 'tx';
    final original = FinanceTransaction(
      id: id,
      accountId: 'cash',
      categoryId: 'Groceries',
      type: FinanceTransactionType.expense,
      amountPaise: 125,
      transactionDate: _date,
      createdAt: _date,
      updatedAt: _date,
    );
    final repo = _Transactions()
      ..entries = [original]
      ..staleEdit = true;
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit transaction'));
    await tester.pumpAndSettle();
    final latest = FinanceTransaction.fromMap({
      ...original.toMap(),
      'amount_paise': 330,
      'updated_at_ms': original.updatedAt.millisecondsSinceEpoch + 1,
    });
    repo.entries = [latest];
    final field = find.widgetWithText(TextFormField, 'Amount (₹)');
    await tester.enterText(field, '5.25');
    final save = find.text('Save Expense');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('5.25'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save Expense'),
          )
          .onPressed,
      isNull,
    );
    final reload = find.text('Reload transaction');
    await tester.ensureVisible(reload);
    await tester.tap(reload);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and reload'));
    await tester.pumpAndSettle();
    expect(find.text('3.30'), findsOneWidget);
    expect(repo.edits.single.updatedAt, original.updatedAt);
    await tester.enterText(field, '4.30');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.edits.last.updatedAt, latest.updatedAt);
  });

  testWidgets(
    'referenced history permits a note edit without changing financial fields',
    (tester) async {
      final original = FinanceTransaction(
        id: 'referenced',
        accountId: 'cash',
        categoryId: 'Groceries',
        type: FinanceTransactionType.expense,
        amountPaise: 125,
        transactionDate: _date,
        createdAt: _date,
        updatedAt: _date,
      );
      final repo = _Transactions()
        ..entries = [original]
        ..referenced = true;
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      final referenceGate = repo.referenceGate = Completer<void>();
      await tester.tap(find.byTooltip('Edit transaction'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      final noteField = find.widgetWithText(TextFormField, 'Note (optional)');
      final beforeCheck = tester.getRect(noteField);
      expect(find.byType(LinearProgressIndicator), findsWidgets);
      referenceGate.complete();
      await tester.pumpAndSettle();
      expect(tester.getRect(noteField), beforeCheck);

      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextFormField, 'Amount (₹)');
      expect(tester.widget<TextFormField>(field).enabled, isFalse);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Note (optional)'),
        'Only note',
      );
      await tester.pump();
      final save = find.text('Save note only');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.edits.single.toMap(), {
        ...original.toMap(),
        'note': 'Only note',
      });
    },
  );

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
      await _openOrdinary(tester);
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
      final save = find.text('Save Income');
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
      repo.failHistoryAfterSave = true;
      final gate = repo.saveGate = Completer<void>();
      await tester.tap(save);
      await tester.pump();
      expect(find.text('Saving…'), findsOneWidget);
      await tester.tap(find.text('Saving…'), warnIfMissed: false);
      await tester.pump();
      expect(repo.saves.map((draft) => draft.id), ['created', 'created']);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Transaction saved.'), findsOneWidget);
      expect(find.text('Unable to load transactions.'), findsOneWidget);
      repo.failHistory = false;
      final retry = find.text('Retry');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(repo.saves, hasLength(2));
      expect(find.text('Income · +₹1.23'), findsOneWidget);
      expect(find.text('Fixture note'), findsOneWidget);
    },
  );

  testWidgets(
    'confirming discard preserves the draft until explicitly discarded',
    (tester) async {
      final repo = _Transactions();
      await _mount(tester, repo, const FinanceTransactionsScreen());
      await tester.pumpAndSettle();
      await _openOrdinary(tester);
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
      expect(find.text('Expense · -₹1.25'), findsOneWidget);
      expect(find.text('Old wallet (archived)'), findsOneWidget);
      expect(find.text('Old category (archived)'), findsOneWidget);
      expect(find.text('Dec 12, 2026'), findsOneWidget);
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

  testWidgets('corrections keep their labels and balance direction', (
    tester,
  ) async {
    final repo = _Transactions();
    repo.entries = [
      FinanceTransaction(
        id: 'refund-row',
        accountId: 'cash',
        categoryId: 'Groceries',
        type: FinanceTransactionType.expenseRefund,
        amountPaise: 100000,
        referenceTransactionId: 'orig-row',
        transactionDate: _date,
        createdAt: _date,
        updatedAt: _date,
      ),
      FinanceTransaction(
        id: 'reversal-row',
        accountId: 'cash',
        categoryId: 'Salary',
        type: FinanceTransactionType.incomeReversal,
        amountPaise: 60000,
        referenceTransactionId: 'orig-income',
        transactionDate: _date,
        createdAt: _date,
        updatedAt: _date,
      ),
    ];
    await _mount(tester, repo, const FinanceTransactionsScreen());
    await tester.pumpAndSettle();

    // A refund returns money (plus, income tone); a reversal takes income
    // back (minus, expense tone). Never ordinary income/expense (proposal
    // section 18.2). Corrections remain visible in the default list; the
    // type filter chips are deliberately not extended for them (PF-03).
    expect(
      find.text('Expense refund · +${MoneyUtils.formatPaise(100000)}'),
      findsOneWidget,
    );
    expect(
      find.text('Income reversal · ${MoneyUtils.formatPaise(-60000)}'),
      findsOneWidget,
    );
    expect(
      find.text('Income · +${MoneyUtils.formatPaise(100000)}'),
      findsNothing,
    );
    expect(
      find.text('Expense · ${MoneyUtils.formatPaise(-60000)}'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
