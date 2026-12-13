import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_report_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_reports_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transactions_screen.dart';

final _now = DateTime(2026, 12, 13, 12);

class _Reports extends Fake implements FinanceReportRepository {
  final requests = <({List<FinanceReportPeriod> periods, String? accountId})>[];
  bool unsupported = false;

  @override
  Future<List<FinanceReport>> getReports(
    List<FinanceReportPeriod> periods, {
    String? accountId,
  }) async {
    requests.add((periods: periods, accountId: accountId));
    return [
      for (final (index, period) in periods.indexed)
        FinanceReport(
          period: period,
          accountCount: accountId == null ? 2 : 1,
          accountId: accountId,
          openingBalancePaise: BigInt.from(50000),
          openingCapitalPaise: BigInt.from(2500),
          incomePaise: BigInt.from(index == 0 ? 20000 : 30000),
          expensePaise: BigInt.from(index == 0 ? 10000 : 12000),
          incomingTransfersPaise: BigInt.from(100),
          outgoingTransfersPaise: BigInt.from(300),
          closingBalancePaise: unsupported
              ? null
              : BigInt.from(index == 0 ? 62300 : 70300),
          expenseByCategory: const {},
          entryCount: 3,
          futureDatedEntries: index,
          unsupportedEntries: unsupported ? 1 : 0,
        ),
    ];
  }
}

class _Accounts extends Fake implements FinanceAccountRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async => [
    for (final (id, label, archived) in [
      ('bank', 'Bank', false),
      ('wallet', 'Old wallet', true),
    ])
      FinanceAccount(
        id: id,
        name: label,
        type: FinanceAccountType.cash,
        openingBalancePaise: 0,
        openingBalanceDate: _now,
        isArchived: archived,
        createdAt: _now,
        updatedAt: _now,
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
  }) async => [];
}

class _EmptyPage extends Fake implements FinanceTransactionPage {
  @override
  List<FinanceTransaction> get entries => [];

  @override
  FinanceTransactionCursor? get next => null;
}

class _Ledger extends Fake implements FinanceTransactionRepository {
  ({String? account, DateTime? from, DateTime? until})? requested;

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
    requested = (
      account: accountId,
      from: fromInclusive,
      until: beforeExclusive,
    );
    return _EmptyPage();
  }

  @override
  Future<FinanceTransactionTotals> getSummary({
    String? accountId,
    String? categoryId,
    FinanceTransactionType? type,
    DateTime? fromInclusive,
    DateTime? beforeExclusive,
    String? search,
  }) async => (incomePaise: 0, expensePaise: 0);

  @override
  Future<int> getAccountBalancePaise(String accountId) async => 0;
}

Future<void> _mount(
  WidgetTester tester,
  _Reports repo,
  _Ledger ledger, {
  bool narrow = false,
}) async {
  tester.view.physicalSize = narrow
      ? const Size(320, 640)
      : const Size(800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        financeReportRepositoryProvider.overrideWithValue(repo),
        financeAccountRepositoryProvider.overrideWithValue(_Accounts()),
        financeCategoryRepositoryProvider.overrideWithValue(_Categories()),
        financeTransactionRepositoryProvider.overrideWithValue(ledger),
        financeTransactionClockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp(
        theme: narrow ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(narrow ? 2 : 1)),
          child: child!,
        ),
        home: const FinanceReportsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'reports compare periods and open matching archived account history',
    (tester) async {
      final repo = _Reports();
      final ledger = _Ledger();
      await _mount(tester, repo, ledger);
      expect(repo.requests.single.accountId, isNull);
      expect(find.text('Includes archived accounts'), findsOneWidget);
      expect(find.text('₹703.00'), findsOneWidget);
      expect(find.text('60.00%'), findsOneWidget);
      expect(find.text('Includes 1 future-dated entry.'), findsOneWidget);
      expect(find.text('Previous period'), findsOneWidget);
      await _tap(tester, find.widgetWithText(ChoiceChip, 'Week'));
      expect(
        repo.requests.last.periods.last.firstDate,
        DateTime.utc(2026, 12, 7),
      );
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await _tap(tester, find.text('Old wallet (archived)').last);
      expect(repo.requests.last.accountId, 'wallet');
      await tester.dragUntilVisible(
        find.text('View transactions'),
        find.byType(ListView),
        const Offset(0, -180),
      );
      await _tap(tester, find.text('View transactions'));
      expect(find.byType(FinanceTransactionsScreen), findsOneWidget);
      expect(ledger.requested, (
        account: 'wallet',
        from: DateTime(2026, 12, 7),
        until: DateTime(2026, 12, 14),
      ));
    },
  );

  testWidgets('custom dates update the report with an inclusive selection', (
    tester,
  ) async {
    final repo = _Reports();
    await _mount(tester, repo, _Ledger());
    await _tap(tester, find.widgetWithText(ChoiceChip, 'Custom'));
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    await _tap(tester, find.text('5').hitTestable().first);
    await _tap(tester, find.text('8').hitTestable().first);
    await _tap(tester, find.text('Save'));
    final period = repo.requests.last.periods.last;
    expect(period.kind, FinancePeriodKind.custom);
    expect(period.firstDate, DateTime.utc(2026, 12, 5));
    expect(period.lastDate, DateTime.utc(2026, 12, 8));
  });

  testWidgets(
    'a narrow dark report keeps filters and unavailable balances visible at 2×',
    (tester) async {
      final repo = _Reports()..unsupported = true;
      await _mount(tester, repo, _Ledger(), narrow: true);
      await _tap(tester, find.byTooltip('Previous period'));
      expect(repo.requests.last.periods.last.firstDate, DateTime.utc(2026, 11));
      await tester.dragUntilVisible(
        find.text('Unavailable'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      expect(
        find.text('Legacy entries prevent full balance reconciliation.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(640, 340);
      await tester.pumpAndSettle();
      final next = find.byTooltip('Next period');
      await tester.dragUntilVisible(
        next.hitTestable(),
        find.byType(ListView),
        const Offset(0, 180),
      );
      await _tap(tester, next);
      expect(repo.requests.last.periods.last.firstDate, DateTime.utc(2026, 12));
      expect(tester.takeException(), isNull);
    },
  );
}
