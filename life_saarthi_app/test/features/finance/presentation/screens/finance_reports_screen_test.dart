import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_budget.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_report_period.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_transaction.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_analytics_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_report_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_transaction_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_analytics_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_report_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_ledger_revision_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_analytics_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_reports_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transactions_screen.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

final _now = DateTime(2026, 12, 13, 12);

class _Reports extends Fake implements FinanceReportRepository {
  final requests = <({List<FinanceReportPeriod> periods, String? accountId})>[];
  bool unsupported = false;
  bool balanced = false;

  /// Phase 6A (D14): a derived closing beyond the supported range fails
  /// closed to null with NO unsupported entries — the range-reason note.
  bool overflow = false;

  /// A genuine zero closing must render as zero, never as Unavailable.
  bool zero = false;
  Completer<void>? pending;

  @override
  Future<List<FinanceReport>> getReports(
    List<FinanceReportPeriod> periods, {
    String? accountId,
  }) async {
    requests.add((periods: periods, accountId: accountId));
    await pending?.future;
    return [
      for (final (index, period) in periods.indexed)
        FinanceReport(
          period: period,
          accountCount: accountId == null ? 2 : 1,
          accountId: accountId,
          openingBalancePaise: BigInt.from(50000),
          openingCapitalPaise: BigInt.from(2500),
          incomePaise: BigInt.from(index == 0 ? 20000 : 30000),
          expensePaise: BigInt.from(
            index == 0 ? 10000 : (balanced ? 30000 : 12000),
          ),
          incomingTransfersPaise: BigInt.from(100),
          outgoingTransfersPaise: BigInt.from(300),
          closingBalancePaise: zero
              ? BigInt.zero
              : unsupported || overflow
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
  }) async => [
    FinanceCategory(
      id: 'groceries',
      name: 'Household groceries',
      type: FinanceCategoryType.expense,
      createdAt: _now,
      updatedAt: _now,
    ),
  ];
}

class _EmptyPage extends Fake implements FinanceTransactionPage {
  @override
  List<FinanceTransaction> get entries => [];

  @override
  FinanceTransactionCursor? get next => null;
}

class _Ledger extends Fake implements FinanceTransactionRepository {
  ({String? account, DateTime? from, DateTime? until})? requested;
  String? requestedCategory;
  FinanceTransactionType? requestedType;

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
    requestedCategory = categoryId;
    requestedType = type;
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

class _Analytics extends Fake implements FinanceAnalyticsRepository {
  int reads = 0;

  @override
  Future<FinanceAnalytics> getAnalytics(FinanceReportRequest request) async {
    reads++;
    final expense = BigInt.from(2500);
    final income = BigInt.from(1800);
    final budget = FinanceBudget(
      id: 'food',
      month: request.period.firstDate,
      categoryId: 'groceries',
      limitPaise: 3000,
      isArchived: false,
      createdAt: _now,
      updatedAt: _now,
    );
    return FinanceAnalytics(
      period: request.period,
      incomePaise: income,
      expensePaise: expense,
      previous: null,
      trend: [
        FinanceReport(
          period: request.period,
          accountId: null,
          accountCount: 2,
          openingBalancePaise: BigInt.from(10000),
          openingCapitalPaise: BigInt.zero,
          incomePaise: income,
          expensePaise: expense,
          incomingTransfersPaise: BigInt.zero,
          outgoingTransfersPaise: BigInt.zero,
          closingBalancePaise: BigInt.from(9300),
          expenseByCategory: {'groceries': expense},
          entryCount: 2,
          futureDatedEntries: 0,
          unsupportedEntries: 0,
        ),
      ],
      spendingByCategory: [(categoryId: 'groceries', amountPaise: expense)],
      budgets: [FinanceBudgetProgress(budget: budget, spentPaise: expense)],
      futureDatedEntries: 0,
    );
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Reports repo,
  _Ledger ledger, {
  bool narrow = false,
  FinanceAnalyticsRepository? analytics,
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
        if (analytics != null)
          financeAnalyticsRepositoryProvider.overrideWithValue(analytics),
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
        home: analytics == null
            ? const FinanceReportsScreen()
            : const FinanceAnalyticsScreen(),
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
  testWidgets('balanced activity remains visible in the report', (
    tester,
  ) async {
    await _mount(tester, _Reports()..balanced = true, _Ledger());
    expect(
      find.text('Activity recorded. Net income after expenses is zero.'),
      findsOneWidget,
    );
    expect(
      find.text('No transactions in this period. Try another period.'),
      findsNothing,
    );
  });

  testWidgets('report keeps its loaded scope during a ledger refresh', (
    tester,
  ) async {
    final repo = _Reports();
    await _mount(tester, repo, _Ledger());
    final title = find.text('Closing balance');
    final originalPosition = tester.getTopLeft(title);
    final container = ProviderScope.containerOf(tester.element(title));
    final pending = repo.pending = Completer<void>();
    container
        .read(financeLedgerRevisionProvider.notifier)
        .recordChange(FinanceTransactionType.expense);
    await tester.pump();
    await tester.pump();
    expect(repo.requests, hasLength(2));
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(title), originalPosition);
    pending.complete();
    await tester.pumpAndSettle();
    expect(repo.requests, hasLength(2));
  });

  testWidgets(
    'analytics gives exact accessible values and the category link opens matching expenses',
    (tester) async {
      final repo = _Analytics();
      final ledger = _Ledger();
      await _mount(tester, _Reports(), ledger, narrow: true, analytics: repo);
      final groceries = find.text('Household groceries').hitTestable();
      await tester.dragUntilVisible(
        groceries,
        find.byType(ListView),
        const Offset(0, -150),
      );
      expect(find.text('Spending by category'), findsOneWidget);
      expect(find.text('₹25.00'), findsWidgets);
      final bar = find.byType(LinearProgressIndicator).first;
      final barColors = Theme.of(tester.element(bar)).colorScheme;
      expect(
        tester.widget<LinearProgressIndicator>(bar).backgroundColor,
        barColors.surfaceContainerHighest,
      );
      await _tap(tester, groceries.first);
      expect(ledger.requestedCategory, 'groceries');
      expect(ledger.requestedType, FinanceTransactionType.expense);
      expect(ledger.requested, (
        account: null,
        from: DateTime(2026, 12),
        until: DateTime(2027, 1),
      ));
      await tester.pageBack();
      await tester.pumpAndSettle();
      final reads = repo.reads;
      final savings = find.widgetWithText(ChoiceChip, 'Savings');
      await tester.dragUntilVisible(
        savings.hitTestable(),
        find.byType(ListView),
        const Offset(0, -160),
      );
      var analyticsRebuilds = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        // Sampling starts after the screen has settled and before the tap.
        if (element.widget is FinanceAnalyticsScreen) {
          analyticsRebuilds++;
        }
      };
      try {
        await _tap(tester, savings);
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }
      expect(analyticsRebuilds, 1);
      expect(find.text('-₹7.00'), findsOneWidget);
      expect(repo.reads, reads);
      final limit = find.text('Limit ₹30.00').hitTestable();
      await tester.dragUntilVisible(
        limit,
        find.byType(ListView),
        const Offset(0, -140),
      );
      expect(limit, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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

  for (final analytics in [false, true]) {
    testWidgets(
      'historical period blocks future navigation and typed end (analytics = $analytics)',
      (tester) async {
        await _mount(
          tester,
          _Reports(),
          _Ledger(),
          analytics: analytics ? _Analytics() : null,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (widget) =>
                      widget is IconButton && widget.tooltip == 'Next period',
                ),
              )
              .onPressed,
          isNull,
        );
        await _tap(tester, find.widgetWithText(ChoiceChip, 'Custom'));
        final picker = find.byType(DateRangePickerDialog);
        final dialog = tester.widget<DateRangePickerDialog>(picker);
        expect(dialog.lastDate, DateTime(2026, 12, 13));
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
        expect(dialog.initialDateRange!.end, dialog.lastDate);
      },
    );
  }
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

  testWidgets(
    'an out-of-range closing balance renders Unavailable with the range note, never a zero',
    (tester) async {
      // Phase 6A (D14): the derived closing fails closed beyond the
      // supported range; the note stays cause-accurate (range, not legacy
      // entries) and a genuine zero never replaces the unsupported figure.
      await _mount(tester, _Reports()..overflow = true, _Ledger());
      expect(find.text('Unavailable'), findsOneWidget);
      expect(
        find.text('The balance exceeds the supported amount range.'),
        findsOneWidget,
      );
      expect(
        find.text('Legacy entries prevent full balance reconciliation.'),
        findsNothing,
      );
      expect(
        find.text(MoneyUtils.formatAggregatePaise(BigInt.zero)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a genuine zero closing balance still renders as zero', (
    tester,
  ) async {
    await _mount(tester, _Reports()..zero = true, _Ledger());
    expect(
      find.text(MoneyUtils.formatAggregatePaise(BigInt.zero)),
      findsWidgets,
    );
    expect(find.text('Unavailable'), findsNothing);
    expect(
      find.text('The balance exceeds the supported amount range.'),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
