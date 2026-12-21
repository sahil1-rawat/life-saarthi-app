import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_category.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_category_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_category_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_figures_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transaction_form_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_transfer_form_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_card.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_dashboard_colors.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_opening_balance_summary.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

class _AccountsRepository extends Fake implements FinanceAccountRepository {
  _AccountsRepository([this.accounts = const []]);

  List<FinanceAccount> accounts;
  Future<List<FinanceAccount>> Function()? nextRead;
  Completer<void>? pendingCreate;
  int readCount = 0;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    expect(filter, FinanceAccountFilter.all);
    readCount++;
    final read = nextRead;
    nextRead = null;
    return read == null ? accounts : await read();
  }

  @override
  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    await pendingCreate?.future;
    accounts = [...accounts, account];
    return account;
  }
}

class _CategoriesRepository extends Fake implements FinanceCategoryRepository {
  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceCategory>> getCategories({
    FinanceCategoryFilter filter = FinanceCategoryFilter.active,
    FinanceCategoryType? type,
  }) async => [];
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _AccountsRepository repository, {
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1,
  bool reduceMotion = false,
  Future<int> Function(String)? balance,
}) async {
  final container = ProviderContainer.test(
    overrides: [
      financeAccountRepositoryProvider.overrideWithValue(repository),
      financeCategoryRepositoryProvider.overrideWithValue(
        _CategoriesRepository(),
      ),
      if (balance != null)
        financeCurrentBalanceProvider.overrideWith((_, id) => balance(id)),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: child!,
        ),
        home: const FinanceAccountsScreen(),
      ),
    ),
  );
  return container;
}

Future<void> _select(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Finder _inCard(String id, Finder child) =>
    find.descendant(of: find.byKey(ValueKey(id)), matching: child);

Future<void> _selectLayout(WidgetTester tester, String label) async {
  final control = find.byTooltip('$label view');
  if (control.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      control,
      120,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(control);
  await tester.pumpAndSettle();
  await tester.tap(control);
  await tester.pumpAndSettle();
}

final _refreshButton = find.descendant(
  of: find.byTooltip('Refresh accounts'),
  matching: find.byType(IconButton),
);

final _summary = find.byType(FinanceOpeningBalanceSummary);

Finder _inSummary(String text) => find.descendant(
  of: _summary,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Text &&
        widget.key != const ValueKey('finance-current-total') &&
        widget.data == text,
  ),
);

void main() {
  testWidgets(
    'refresh keeps the current total and card while one balance read is pending',
    (tester) async {
      final accounts = _AccountsRepository([
        makeAccount('bank', balance: 100),
        makeAccount('cash', name: 'Cash', balance: 100),
      ]);
      final pending = {'bank': Completer<int>(), 'cash': Completer<int>()};
      final reads = <String, int>{};
      await _mount(
        tester,
        accounts,
        balance: (id) async {
          final count = reads.update(
            id,
            (value) => value + 1,
            ifAbsent: () => 1,
          );
          return count == 1 ? 200 : await pending[id]!.future;
        },
      );
      await tester.pumpAndSettle();
      final total = find.byKey(const ValueKey('finance-current-total'));
      final initialPosition = tester.getTopLeft(total);
      final bankCard = find.byKey(const ValueKey('bank'));
      final initialCardPosition = tester.getTopLeft(bankCard);
      final accountRefresh = Completer<List<FinanceAccount>>();
      accounts.nextRead = () => accountRefresh.future;

      await tester.tap(_refreshButton);
      await tester.pump();
      expect(find.bySemanticsLabel('Refreshing accounts…'), findsOneWidget);
      expect(tester.getTopLeft(bankCard), initialCardPosition);
      expect(reads, {'bank': 1, 'cash': 1});

      accountRefresh.complete(accounts.accounts);
      await tester.pump();
      await tester.pump();
      expect(reads, {'bank': 2, 'cash': 2});
      expect(accounts.readCount, 2);
      expect(tester.widget<Text>(total).data, MoneyUtils.formatPaise(400));
      expect(tester.getTopLeft(total), initialPosition);
      expect(tester.getTopLeft(bankCard), initialCardPosition);
      expect(
        _inCard('bank', find.text(MoneyUtils.formatPaise(200))),
        findsOneWidget,
      );

      expect(
        find.byTooltip('Updating balances. Showing previous total.'),
        findsOneWidget,
      );
      pending['bank']!.complete(300);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(total).data, MoneyUtils.formatPaise(400));
      pending['cash']!.complete(350);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(total).data, MoneyUtils.formatPaise(650));
      expect(reads, {'bank': 2, 'cash': 2});
    },
  );

  testWidgets(
    'current total waits for every active balance and retries failures',
    (tester) async {
      final pending = Completer<int>();
      final reads = <String>[];
      var retry = false;
      await _mount(
        tester,
        _AccountsRepository([
          makeAccount('bank', balance: 300),
          makeAccount('cash', name: 'Cash', balance: 500),
          makeAccount('archived', name: 'Archived bank', archived: true),
        ]),
        balance: (id) async {
          reads.add(id);
          if (id == 'bank') return -129;
          return retry ? 345 : pending.future;
        },
      );
      final total = find.byKey(const ValueKey('finance-current-total'));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<Text>(total).data, 'Calculating balances…');
      pending.completeError(StateError('Read failed'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(total).data, 'Current total unavailable');
      expect(_inSummary('₹8.00'), findsOneWidget);
      retry = true;
      await tester.tap(find.byTooltip('Retry current total'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(total).data, '₹2.16');
      expect(reads, ['bank', 'cash', 'cash']);
    },
  );

  testWidgets(
    'quick actions open the selected entry and show exact current separately',
    (tester) async {
      final reads = <String>[];
      await _mount(
        tester,
        _AccountsRepository([makeAccount('bank', balance: 201)]),
        balance: (id) async {
          reads.add(id);
          return -129;
        },
      );
      await tester.pumpAndSettle();
      expect(_inCard('bank', find.text('Current balance')), findsOneWidget);
      expect(_inCard('bank', find.text('-₹1.29')), findsOneWidget);
      expect(_inCard('bank', find.text('₹2.01')), findsOneWidget);
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      final form = find.byType(FinanceTransactionFormScreen);
      expect(
        tester.widget<FinanceTransactionFormScreen>(form).initialType,
        FinanceTransactionType.income,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Transfer'));
      await tester.pumpAndSettle();
      expect(find.byType(FinanceTransferFormScreen), findsOneWidget);
      expect(reads, ['bank']);
    },
  );

  testWidgets('shows initial loading and makes one request', (tester) async {
    final pending = Completer<List<FinanceAccount>>();
    final repository = _AccountsRepository()..nextRead = () => pending.future;
    await _mount(tester, repository);

    final spinner = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(spinner.semanticsLabel, 'Loading accounts');
    expect(_summary, findsNothing);
    expect(find.text('No active accounts'), findsNothing);
    expect(tester.widget<IconButton>(_refreshButton).onPressed, isNull);
    await tester.pump(const Duration(milliseconds: 200));
    expect(repository.readCount, 1);

    pending.complete([makeAccount('bank')]);
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('SBI Bank'), findsOneWidget);
  });

  testWidgets('counts both filters, opens archived and switches back', (
    tester,
  ) async {
    final repository = _AccountsRepository([
      makeAccount('active', name: 'Everyday bank'),
      makeAccount('archived', name: 'Old bank', archived: true),
    ]);
    await _mount(tester, repository);
    await tester.pumpAndSettle();

    expect(find.text('Finance'), findsOneWidget);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Everyday bank'), findsOneWidget);
    expect(find.text('Old bank'), findsNothing);
    expect(find.text('Archived (1)'), findsOneWidget);
    expect(
      tester
          .widget<Semantics>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Semantics &&
                  widget.properties.label == 'Active (1)',
            ),
          )
          .properties
          .selected,
      isTrue,
    );

    await _select(tester, 'Archived (1)');
    expect(find.text('Everyday bank'), findsNothing);
    expect(_inCard('archived', find.text('Old bank')), findsOneWidget);
    expect(_inCard('archived', find.text('Archived account')), findsOneWidget);

    await _select(tester, 'Active (1)');
    expect(find.text('Everyday bank'), findsOneWidget);
    expect(find.text('Old bank'), findsNothing);
    expect(repository.readCount, 1);
  });

  testWidgets('shows the empty message for each selected filter', (
    tester,
  ) async {
    await _mount(tester, _AccountsRepository());
    await tester.pumpAndSettle();
    expect(find.text('Active (0)'), findsOneWidget);
    expect(find.text('No active accounts'), findsOneWidget);
    expect(find.text('No archived accounts'), findsNothing);

    await _select(tester, 'Archived (0)');
    expect(find.text('No archived accounts'), findsOneWidget);
    expect(find.text('No active accounts'), findsNothing);
  });

  testWidgets('initial error retry shows progress and loads accounts', (
    tester,
  ) async {
    final repository = _AccountsRepository()
      ..nextRead = () async => throw StateError('Initial read failed.');
    await _mount(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('Unable to load accounts.'), findsOneWidget);
    expect(_summary, findsNothing);
    expect(find.text('No active accounts'), findsNothing);

    final pending = Completer<List<FinanceAccount>>();
    repository.nextRead = () => pending.future;
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pump();
    expect(find.text('Refreshing accounts…'), findsOneWidget);
    expect(_summary, findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('No active accounts'), findsNothing);

    pending.complete([makeAccount('retry', name: 'Recovered account')]);
    await tester.pumpAndSettle();
    expect(find.text('Recovered account'), findsOneWidget);
    expect(find.text('Unable to load accounts.'), findsNothing);
    expect(repository.readCount, 2);
  });

  testWidgets('first carousel selection follows its ID on reordered refresh', (
    tester,
  ) async {
    final repo = _AccountsRepository([
      makeAccount('first'),
      makeAccount('second', name: 'Cash In Hand'),
    ]);
    await _mount(tester, repo);
    await tester.pumpAndSettle();
    await _selectLayout(tester, 'Carousel');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 900));
    await tester.pumpAndSettle();
    repo.accounts = repo.accounts.reversed.toList();
    await tester.tap(_refreshButton);
    await tester.pumpAndSettle();
    expect(find.text('Account 2 of 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('first')), findsOneWidget);
  });
  testWidgets(
    'failed refresh leaves header and total fixed and notice dismissible',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _AccountsRepository([makeAccount('first')]);
      await _mount(
        tester,
        repo,
        textScale: 2,
        themeMode: ThemeMode.dark,
        balance: (_) async => 123,
      );
      await tester.pumpAndSettle();
      final total = find.byKey(
        const ValueKey('finance-current-total'),
        skipOffstage: false,
      );
      final bounds = tester.getRect(total);
      repo.nextRead = () async => throw StateError('fail');
      await tester.tap(_refreshButton);
      for (final ms in [0, 16, 60, 120]) {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.getRect(total), bounds);
        expect(find.byTooltip('Add Account').hitTestable(), findsOneWidget);
      }
      await tester.tap(find.byTooltip('Dismiss account notice'));
      await tester.pumpAndSettle();
      expect(find.text('Unable to refresh accounts.'), findsNothing);
      expect(repo.readCount, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('failed refresh keeps the loaded accounts and allows retry', (
    tester,
  ) async {
    final repository = _AccountsRepository([makeAccount('bank')]);
    await _mount(tester, repository);
    await tester.pumpAndSettle();
    await _selectLayout(tester, 'Grid');
    repository.nextRead = () async => throw StateError('Refresh failed.');

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
    await tester.pumpAndSettle();
    await tester.tap(_refreshButton);
    await tester.pumpAndSettle();
    expect(find.text('Unable to refresh accounts.'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('SBI Bank'),
      80,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('SBI Bank'), findsOneWidget);
    expect(find.text('Active (1)'), findsOneWidget);

    repository.accounts = [makeAccount('updated', name: 'Updated account')];
    await tester.ensureVisible(find.widgetWithText(TextButton, 'Retry'));
    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to refresh accounts.'), findsNothing);
    await tester.scrollUntilVisible(find.text('Updated account'), 80);
    expect(find.text('Updated account'), findsOneWidget);
    expect(
      tester.widget<FinanceAccountCard>(find.byType(FinanceAccountCard)).layout,
      FinanceAccountLayout.grid,
    );
    expect(find.text('SBI Bank'), findsNothing);
    expect(repository.readCount, 3);
  });

  testWidgets('pull-to-refresh updates even when the list is empty', (
    tester,
  ) async {
    final repository = _AccountsRepository();
    await _mount(tester, repository);
    await tester.pumpAndSettle();
    repository.accounts = [makeAccount('pulled', name: 'Refreshed account')];

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 450));
    await tester.pumpAndSettle();
    expect(find.text('Refreshed account'), findsOneWidget);
    expect(find.text('No active accounts'), findsNothing);
    expect(repository.readCount, 2);
  });

  testWidgets(
    'shows and announces masked details and formats the opening date',
    (tester) async {
      final repository = _AccountsRepository([
        makeAccount('with-details', balance: 123456789),
        makeAccount(
          'without-details',
          name: 'Petty cash',
        ).copyWith(bankName: null, lastFourDigits: null),
      ]);
      await _mount(tester, repository);
      await tester.pumpAndSettle();

      expect(
        _inCard('with-details', find.text('State Bank of India')),
        findsOneWidget,
      );
      expect(find.text('•••• 0123'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Account ending in 0123')),
        findsOneWidget,
      );
      expect(find.text('0123'), findsNothing);
      expect(
        _inCard('with-details', find.text('Opening balance')),
        findsOneWidget,
      );
      expect(
        _inCard('with-details', find.text('₹12,34,567.89')),
        findsOneWidget,
      );
      expect(_inCard('with-details', find.text('07/12/2026')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Petty cash'), 80);
      expect(
        find.bySemanticsLabel(RegExp('Opening balance date: 07/12/2026')),
        findsNWidgets(2),
      );
      expect(
        _inCard('with-details', find.text('Current balance')),
        findsOneWidget,
      );
      expect(
        _inCard('with-details', find.text('Balance unavailable')),
        findsOneWidget,
      );
      expect(
        _inCard('without-details', find.textContaining('••••')),
        findsNothing,
      );
      expect(
        _inCard('without-details', find.text('State Bank of India')),
        findsNothing,
      );
    },
  );

  testWidgets('shows each account type with its icon in a scrollable list', (
    tester,
  ) async {
    const types = [
      (FinanceAccountType.savings, 'Savings', Icons.savings_outlined),
      (FinanceAccountType.current, 'Current', Icons.account_balance_outlined),
      (FinanceAccountType.cash, 'Cash', Icons.payments_outlined),
      (
        FinanceAccountType.wallet,
        'Wallet',
        Icons.account_balance_wallet_outlined,
      ),
      (FinanceAccountType.other, 'Other', Icons.credit_card_outlined),
    ];
    await _mount(
      tester,
      _AccountsRepository([
        for (final (type, label, _) in types)
          makeAccount(type.name, name: '$label account').copyWith(type: type),
      ]),
    );
    await tester.pumpAndSettle();

    final accents = <Color?>{};
    for (final (type, label, icon) in types) {
      final name = _inCard(type.name, find.text('$label account'));
      await tester.scrollUntilVisible(name, 160);
      expect(_inCard(type.name, find.text(label)), findsOneWidget);
      expect(_inCard(type.name, find.byIcon(icon)), findsOneWidget);
      accents.add(
        tester
            .widget<CircleAvatar>(_inCard(type.name, find.byType(CircleAvatar)))
            .foregroundColor,
      );
    }
    expect(accents, hasLength(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'renders negative and zero opening balances without changing their signs',
    (tester) async {
      await _mount(
        tester,
        _AccountsRepository([
          makeAccount('negative', balance: -12345),
          makeAccount('zero', balance: 0),
        ]),
      );
      await tester.pumpAndSettle();
      expect(_inCard('negative', find.text('-₹123.45')), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('zero')), 80);
      expect(_inCard('zero', find.text('₹0.00')), findsOneWidget);
      await _selectLayout(tester, 'Grid');
      expect(_inCard('negative', find.text('-₹123.45')), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('zero')), 80);
      expect(_inCard('zero', find.text('₹0.00')), findsOneWidget);
    },
  );

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('uses the ${mode.name} application theme on account cards', (
      tester,
    ) async {
      await _mount(
        tester,
        _AccountsRepository([makeAccount('themed')]),
        themeMode: mode,
      );
      await tester.pumpAndSettle();
      final theme = mode == ThemeMode.dark
          ? AppTheme.darkTheme
          : AppTheme.lightTheme;
      final current = find.byKey(const ValueKey('finance-current-total'));
      final opening = find.text('Total opening balance');
      expect(
        tester.getBottomLeft(current).dy,
        lessThan(tester.getTopLeft(opening).dy),
      );
      expect(
        tester.widget<Text>(current).style!.fontSize,
        greaterThan(tester.widget<Text>(opening).style!.fontSize!),
      );
      final cardContext = tester.element(find.byType(FinanceAccountCard));
      expect(Theme.of(cardContext).brightness, theme.brightness);
      final colors = FinanceDashboardColors.of(cardContext);
      final card = tester.widget<Card>(_inCard('themed', find.byType(Card)));
      expect(card.color, colors.surface);
      expect((card.shape as RoundedRectangleBorder).side, BorderSide.none);
      expect(
        tester.widget<CircleAvatar>(find.byType(CircleAvatar)).backgroundColor,
        colors.accent.withValues(alpha: 0.16),
      );
      expect(find.text('SBI Bank'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'fits long text and the maximum balance at 2x on a small screen',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 520);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final name = 'CommunitySavingsAccount' * 4;
      final bank = 'A regional financial institution with a long name ' * 3;
      final balance = MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise);
      await _mount(
        tester,
        _AccountsRepository([
          makeAccount(
            'long',
            name: name,
            balance: MoneyUtils.maxAbsPaise,
          ).copyWith(bankName: bank),
        ]),
        textScale: 2,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(name), 120);
      expect(find.text(name), findsOneWidget);
      final cardAmount = _inCard('long', find.text(balance));
      await tester.scrollUntilVisible(cardAmount, 120);
      expect(find.text(bank.trim()), findsOneWidget);
      final bounds = tester.getRect(cardAmount);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));
      await tester.scrollUntilVisible(find.text('07/12/2026'), 120);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('list cards put balances alongside the account identity', (
    tester,
  ) async {
    await _mount(
      tester,
      _AccountsRepository([
        makeAccount('first', name: 'Everyday bank'),
        makeAccount('second', name: 'Travel wallet'),
      ]),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const ValueKey('second')), 80);
    final first = tester.getRect(find.byKey(const ValueKey('first')));
    final second = tester.getRect(find.byKey(const ValueKey('second')));
    final name = tester.getRect(find.text('Everyday bank'));
    final balance = tester.getRect(
      _inCard('first', find.text('Current balance')),
    );
    final opening = tester.getRect(
      _inCard('first', find.text('Opening balance')),
    );
    expect(second.left, first.left);
    expect(second.top, greaterThan(first.bottom));
    expect(balance.left, greaterThan(name.left));
    expect(balance.top, lessThan(name.bottom));
    expect(opening.top, greaterThan(balance.bottom));
    expect(opening.bottom, lessThan(first.bottom));
  });

  testWidgets(
    'carousel swipes, labels and selection survive layout switches at 2x',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 650);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _mount(
        tester,
        _AccountsRepository([
          makeAccount('first'),
          makeAccount('second', name: 'Second'),
        ]),
        textScale: 2,
      );
      await tester.pumpAndSettle();
      await _selectLayout(tester, 'Carousel');
      expect(
        tester.getSize(find.byTooltip('Carousel view')).width,
        greaterThanOrEqualTo(48),
      );
      final first = find.byKey(const ValueKey('first'));
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();
      await tester.fling(first, const Offset(-200, 0), 900);
      await tester.pumpAndSettle();
      expect(find.text('Account 2 of 2'), findsOneWidget);
      expect(find.byKey(const ValueKey('second')), findsOneWidget);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
      await tester.pumpAndSettle();
      await _selectLayout(tester, 'List');
      await _selectLayout(tester, 'Carousel');
      expect(find.text('Account 2 of 2'), findsOneWidget);
      final prev = find.byTooltip('Previous account');
      await tester.ensureVisible(prev);
      await tester.pumpAndSettle();
      await tester.tap(prev);
      await tester.pumpAndSettle();
      expect(find.text('Account 1 of 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('switches to two-column grid and filters without a new read', (
    tester,
  ) async {
    final longName = 'CommunitySavingsAccount' * 4;
    final longBank =
        'A financial institution with a particularly long name ' * 3;
    final repository = _AccountsRepository([
      makeAccount(
        'first',
        name: longName,
        balance: MoneyUtils.maxAbsPaise,
      ).copyWith(bankName: longBank),
      makeAccount('second', name: 'Travel wallet'),
      makeAccount('archived', name: 'Old bank', archived: true),
    ]);
    await _mount(tester, repository);
    await tester.pumpAndSettle();
    await _selectLayout(tester, 'Grid');

    final firstCard = find.byKey(const ValueKey('first'));
    final secondCard = find.byKey(const ValueKey('second'));
    final first = tester.getRect(firstCard);
    final second = tester.getRect(secondCard);
    expect(second.top, first.top);
    expect(second.left, greaterThan(first.right));
    expect(tester.widget<Text>(find.text(longName)).maxLines, isNull);
    expect(tester.widget<Text>(find.text(longBank.trim())).maxLines, isNull);
    expect(
      _inCard(
        'first',
        find.text(MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise)),
      ),
      findsOneWidget,
    );
    expect(_inCard('first', find.text('07/12/2026')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _select(tester, 'Archived (1)');
    expect(firstCard, findsNothing);
    expect(_inCard('archived', find.text('Archived account')), findsOneWidget);
    expect(
      tester.widget<FinanceAccountCard>(find.byType(FinanceAccountCard)).layout,
      FinanceAccountLayout.grid,
    );

    await _select(tester, 'Active (2)');
    expect(firstCard, findsOneWidget);
    await _selectLayout(tester, 'List');
    await tester.scrollUntilVisible(secondCard, 80);
    expect(tester.getTopLeft(firstCard).dx, tester.getTopLeft(secondCard).dx);
    expect(repository.readCount, 1);
  });

  for (final (width, scale) in [(320.0, 1.0), (700.0, 2.0)]) {
    testWidgets('grid uses one column at ${width}px and ${scale}x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await _mount(
        tester,
        _AccountsRepository([
          makeAccount('first', name: 'Daily account'),
          makeAccount('second', name: 'Savings account'),
        ]),
        textScale: scale,
      );
      await tester.pumpAndSettle();
      await _selectLayout(tester, 'Grid');

      final first = find.byKey(const ValueKey('first'));
      final second = find.byKey(const ValueKey('second'));
      await tester.scrollUntilVisible(second, 100);
      expect(
        tester.widget<FinanceAccountCard>(first).layout,
        FinanceAccountLayout.grid,
      );
      final firstBounds = tester.getRect(first);
      final secondBounds = tester.getRect(second);
      expect(secondBounds.left, firstBounds.left);
      expect(secondBounds.top, greaterThan(firstBounds.bottom));
      expect(secondBounds.right, lessThanOrEqualTo(width));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('keeps grid empty states and respects reduced motion', (
    tester,
  ) async {
    final repository = _AccountsRepository();
    await _mount(tester, repository, reduceMotion: true);
    await tester.pumpAndSettle();
    await _selectLayout(tester, 'Grid');
    expect(find.text('No active accounts'), findsOneWidget);
    await _select(tester, 'Archived (0)');
    expect(find.text('No archived accounts'), findsOneWidget);
    await _select(tester, 'Active (0)');
    expect(find.text('No active accounts'), findsOneWidget);
    expect(repository.readCount, 1);

    repository.accounts = [makeAccount('new')];
    await tester.tap(find.byTooltip('Refresh accounts'));
    await tester.pumpAndSettle();
    final animation = tester.widget<TweenAnimationBuilder<double>>(
      find.byKey(const ValueKey(FinanceAccountLayout.grid)),
    );
    expect(animation.duration, Duration.zero);
    expect(find.text('SBI Bank'), findsOneWidget);
    expect(_inSummary('₹1,000.00'), findsOneWidget);
    expect(repository.readCount, 2);
  });

  testWidgets('reacts to mutations and prevents refresh while saving', (
    tester,
  ) async {
    final repository = _AccountsRepository([makeAccount('previous')])
      ..pendingCreate = Completer<void>();
    final container = await _mount(tester, repository);
    await tester.pumpAndSettle();
    final write = container
        .read(financeAccountNotifierProvider.notifier)
        .createAccount(makeAccount('new', name: 'New account'));
    await tester.pump();

    expect(find.text('Saving account changes…'), findsOneWidget);
    expect(find.text('SBI Bank'), findsOneWidget);
    expect(tester.widget<IconButton>(_refreshButton).onPressed, isNull);
    expect(repository.readCount, 1);

    repository.pendingCreate!.complete();
    await write;
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('New account'), 80);
    expect(find.text('New account'), findsOneWidget);
    expect(_inSummary('₹2,000.00'), findsOneWidget);
    expect(find.text('Active (2)'), findsOneWidget);
    expect(find.text('Saving account changes…'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(repository.readCount, 2);
  });

  testWidgets(
    'puts icon actions in one header and layout icons beside My accounts',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await _mount(
        tester,
        _AccountsRepository(),
        textScale: 2,
        themeMode: ThemeMode.dark,
      );
      await tester.pumpAndSettle();

      final title = tester.getRect(find.text('Finance'));
      final refresh = tester.getRect(find.byTooltip('Refresh accounts'));
      final add = tester.getRect(find.byTooltip('Add Account'));
      expect(add.center.dy, refresh.center.dy);
      expect(refresh.left, greaterThan(title.left));
      expect(add.left, greaterThan(refresh.right));
      expect(find.bySemanticsLabel('Add Account'), findsOneWidget);
      expect(find.text('Add Account'), findsNothing);

      final heading = find.text('My accounts');
      await tester.scrollUntilVisible(heading, 120);
      final section = tester.getRect(heading);
      final list = tester.getRect(find.byTooltip('List view'));
      final grid = tester.getRect(find.byTooltip('Grid view'));
      expect(list.center.dy, closeTo(section.center.dy, 1));
      expect(grid.center.dy, list.center.dy);
      expect(find.text('Grid'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('shows a real zero total for a successfully loaded empty list', (
    tester,
  ) async {
    await _mount(tester, _AccountsRepository());
    await tester.pumpAndSettle();
    expect(_inSummary('Total opening balance'), findsOneWidget);
    expect(_inSummary('₹0.00'), findsOneWidget);
    expect(_inSummary('Active accounts: 0'), findsOneWidget);
    expect(_inSummary('Archived accounts: 0'), findsOneWidget);
  });

  testWidgets(
    'summary includes signed and duplicate active balances but excludes archived ones',
    (tester) async {
      final repository = _AccountsRepository([
        makeAccount('first', balance: 12000),
        makeAccount('second', balance: 12000),
        makeAccount('debt', balance: -30000),
        makeAccount('archived', balance: 90000, archived: true),
      ]);
      await _mount(tester, repository);
      await tester.pumpAndSettle();
      expect(_inSummary('-₹60.00'), findsOneWidget);
      expect(_inSummary('Active accounts: 3'), findsOneWidget);
      expect(_inSummary('Archived accounts: 1'), findsOneWidget);

      await _select(tester, 'Archived (1)');
      expect(_inSummary('-₹60.00'), findsOneWidget);
      expect(repository.readCount, 1);
    },
  );

  testWidgets(
    'reports an out-of-range total and recovers after cancelling balances',
    (tester) async {
      final maximum = makeAccount('max', balance: MoneyUtils.maxAbsPaise);
      final additional = makeAccount('extra', balance: 1);
      final repository = _AccountsRepository([maximum, additional]);
      await _mount(tester, repository);
      await tester.pumpAndSettle();
      expect(_inSummary('Total unavailable'), findsOneWidget);
      expect(
        _inSummary('The total exceeds the supported amount range.'),
        findsOneWidget,
      );
      expect(
        _inSummary(MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise)),
        findsNothing,
      );
      expect(_inSummary('Active accounts: 2'), findsOneWidget);

      repository.accounts = [
        maximum,
        additional,
        makeAccount('offset', balance: -1),
      ];
      await tester.tap(find.byTooltip('Refresh accounts'));
      await tester.pumpAndSettle();
      expect(_inSummary('Total unavailable'), findsNothing);
      expect(
        _inSummary(MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise)),
        findsOneWidget,
      );
      expect(_inSummary('Active accounts: 3'), findsOneWidget);
    },
  );
}
