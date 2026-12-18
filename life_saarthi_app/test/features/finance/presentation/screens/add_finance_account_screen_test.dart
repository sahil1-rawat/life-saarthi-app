import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/providers/database_provider.dart';
import 'package:life_saarthi_app/core/services/database_service.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/utils/date_time_utils.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/add_finance_account_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_form_colors.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_preview.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_type_tile.dart';
import 'package:life_saarthi_app/features/finance/utils/finance_date_utils.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../providers/finance_account_notifier_test.dart' show initialState;

final _time = DateTime.utc(2026, 12, 8, 23, 45);
final _date = FinanceDateUtils.dateOnly(_time.toLocal());

class _Repository extends Fake implements FinanceAccountRepository {
  final accounts = <FinanceAccount>[];
  Completer<void>? saveGate;
  bool failSave = false;
  bool failNextRead = false;
  FinanceAccountValidationError? validationError;
  int writes = 0;
  int reads = 0;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    reads++;
    if (failNextRead) {
      failNextRead = false;
      throw StateError('Test read failure');
    }
    return List.of(accounts);
  }

  @override
  Future<FinanceAccount> createAccount(FinanceAccount account) async {
    writes++;
    await saveGate?.future;
    if (validationError case final error?) throw error;
    if (failSave) throw StateError('Sensitive database details');
    accounts.add(account);
    return account;
  }
}

ProviderContainer _container({
  _Repository? repository,
  DatabaseService? database,
  DateTime Function()? clock,
}) => ProviderContainer.test(
  overrides: [
    financeAccountClockProvider.overrideWithValue(clock ?? () => _time),
    if (repository != null)
      financeAccountRepositoryProvider.overrideWithValue(repository),
    if (database != null) databaseProvider.overrideWithValue(database),
  ],
);

Future<void> _mount(
  WidgetTester tester,
  ProviderContainer container, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  bool reduceMotion = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: reduceMotion,
        ),
        child: child!,
      ),
      home: UncontrolledProviderScope(
        container: container,
        child: Navigator(
          onGenerateRoute: (_) =>
              MaterialPageRoute(builder: (_) => const FinanceAccountsScreen()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

final _saveButton = find.widgetWithText(FilledButton, 'Create Account');
final _preview = find.byType(FinanceAccountPreview);

Finder _inPreview(Finder child) =>
    find.descendant(of: _preview, matching: child);

Finder _typeTile(String label) =>
    find.widgetWithText(FinanceAccountTypeTile, label);

String _fieldValue(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

Future<void> _openForm(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Add Account'));
  await tester.pumpAndSettle();
  expect(find.byType(AddFinanceAccountScreen), findsOneWidget);
}

Future<void> _fill(WidgetTester tester, String label, String value) async {
  if (label == 'Bank name (optional)' ||
      label == 'Last four digits (optional)') {
    await _setBankExpanded(tester, true);
  }
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
}

Future<void> _setBankExpanded(WidgetTester tester, bool expanded) async {
  final isExpanded = _field('Bank name (optional)').evaluate().isNotEmpty;
  if (isExpanded == expanded) return;
  final header = find.widgetWithText(InkWell, 'Bank details');
  await tester.pumpAndSettle();
  await tester.ensureVisible(header);
  await tester.pumpAndSettle();
  await tester.tap(header);
  await tester.pumpAndSettle();
}

Future<void> _selectType(WidgetTester tester, String label) async {
  final tile = _typeTile(label);
  await tester.pumpAndSettle();
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.ensureVisible(_saveButton);
  await tester.pumpAndSettle();
  await tester.tap(_saveButton);
}

void _expectSuccessToast() {
  expect(find.text('Account added.'), findsOneWidget);
  AppToast.dismiss();
}

void main() {
  tearDown(AppToast.dismiss);

  testWidgets('opens from empty accounts and uses the injected local date', (
    tester,
  ) async {
    final repository = _Repository();
    await _mount(tester, _container(repository: repository));
    expect(find.text('No active accounts'), findsOneWidget);
    await _openForm(tester);

    expect(
      tester.widget<TextField>(_field('Account name')).controller!.text,
      '',
    );
    expect(
      tester.widget<TextField>(_field('Opening balance')).controller!.text,
      '0',
    );
    expect(
      find.text('Opening balance date: ${DateTimeUtils.formatDate(_date)}'),
      findsOneWidget,
    );
    expect(find.text('New Account'), findsOneWidget);
    expect(_field('Bank name (optional)'), findsNothing);
    expect(_field('Last four digits (optional)'), findsNothing);
    await _setBankExpanded(tester, true);
    expect(_field('Bank name (optional)'), findsOneWidget);
    expect(_field('Last four digits (optional)'), findsOneWidget);
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text('Enter an account name.'), findsOneWidget);
    expect(find.text('Select an account type.'), findsOneWidget);
    expect(repository.writes, 0);
  });

  testWidgets(
    'rapid amount edits immediately replace the previous preview in place',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(700, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await _mount(tester, _container(repository: _Repository()));
      await _openForm(tester);
      final rect = tester.getRect(_preview);
      final field = tester
          .widget<TextField>(_field('Opening balance'))
          .controller!;
      var previous = '₹0.00';
      for (final value in ['1', '12', '123', '12']) {
        field.text = value;
        await tester.pump(const Duration(milliseconds: 16));
        expect(_inPreview(find.text(previous)), findsNothing);
        previous = '₹$value.00';
        expect(_inPreview(find.text(previous)), findsOneWidget);
        expect(tester.getRect(_preview), rect);
      }
    },
  );
  testWidgets(
    'duplicate Cash In Hand stays on form and Back preserves carousel without leaking failure',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(700, 1450));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = _Repository()
        ..validationError = FinanceAccountValidationError.duplicateNameAndType;
      for (final name in ['Other', 'Cash In Hand']) {
        repo.accounts.add(
          FinanceAccount(
            id: name,
            name: name,
            type: FinanceAccountType.cash,
            openingBalancePaise: 100,
            openingBalanceDate: _date,
            createdAt: _time,
            updatedAt: _time,
          ),
        );
      }
      await _mount(tester, _container(repository: repo));
      await tester.tap(find.byTooltip('Carousel view'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Next account'));
      await tester.pumpAndSettle();
      final selected = find.byKey(const ValueKey('Cash In Hand'));
      final bounds = tester.getRect(selected);
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Cash In Hand');
      await _selectType(tester, 'Cash');
      await _tapSave(tester);
      await tester.tap(_saveButton);
      await tester.pumpAndSettle();
      expect(repo.writes, 1);
      expect(
        find.text('An account with this name and type already exists.'),
        findsOneWidget,
      );
      expect(_fieldValue(tester, 'Account name'), 'Cash In Hand');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(AddFinanceAccountScreen), findsNothing);
      expect(tester.getRect(selected), bounds);
      expect(find.text('Unable to save account changes.'), findsNothing);
      expect(repo.reads, 1);
    },
  );
  testWidgets('requires a nonblank name, an account type and a balance', (
    tester,
  ) async {
    final repository = _Repository();
    await _mount(tester, _container(repository: repository));
    await _openForm(tester);
    await _fill(tester, 'Account name', '   ');
    await _fill(tester, 'Opening balance', '');
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(find.text('Enter an account name.'), findsOneWidget);
    expect(find.text('Select an account type.'), findsOneWidget);
    expect(find.text('Enter an opening balance.'), findsOneWidget);
    final reads = repository.reads;
    await _fill(tester, 'Account name', 'Cash In Hand');
    await _fill(tester, 'Opening balance', '12');
    await tester.pumpAndSettle();
    expect(find.text('Enter an account name.'), findsNothing);
    expect(find.text('Enter an opening balance.'), findsNothing);
    expect(repository.reads, reads);
    expect(repository.writes, 0);
  });

  for (final (type, label, input, paise) in [
    (FinanceAccountType.savings, 'Savings', '1,234.56', 123456),
    (FinanceAccountType.current, 'Current', '-42.09', -4209),
    (FinanceAccountType.cash, 'Cash', '0', 0),
    (FinanceAccountType.wallet, 'Wallet', '0.01', 1),
    (
      FinanceAccountType.other,
      'Other',
      MoneyUtils.toPlainRupees(MoneyUtils.maxAbsPaise),
      MoneyUtils.maxAbsPaise,
    ),
  ]) {
    testWidgets('saves $label with exact paise and returns to the account list', (
      tester,
    ) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', '  My $label  ');
      await _selectType(tester, label);
      await _fill(tester, 'Opening balance', input);
      await _fill(tester, 'Bank name (optional)', '   ');
      await _tapSave(tester);
      await tester.pumpAndSettle();

      final account = repository.accounts.single;
      expect(
        account.id,
        matches(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      );
      expect(account.name, 'My $label');
      expect(account.type, type);
      expect(account.openingBalancePaise, paise);
      expect(account.openingBalanceDate, _date);
      expect(account.createdAt, _time);
      expect(account.updatedAt, _time);
      expect(account.currency, FinanceCurrency.inr);
      expect(account.isArchived, isFalse);
      expect(account.bankName, isNull);
      expect(account.lastFourDigits, isNull);
      expect(find.byType(AddFinanceAccountScreen), findsNothing);
      expect(find.text('My $label'), findsOneWidget);
      _expectSuccessToast();
    });
  }

  testWidgets(
    'rejects invalid amounts, excess precision and out-of-range values',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Savings account');
      await _selectType(tester, 'Savings');

      for (final (input, error) in [
        ('abc', 'Enter a valid amount with up to two decimal places.'),
        ('1.005', 'Enter a valid amount with up to two decimal places.'),
        ('90071992547409.92', 'Amount exceeds the supported monetary limit.'),
        ('-90071992547409.92', 'Amount exceeds the supported monetary limit.'),
      ]) {
        await _fill(tester, 'Opening balance', input);
        await _tapSave(tester);
        await tester.pumpAndSettle();
        expect(find.text(error), findsOneWidget);
        expect(
          tester.widget<TextField>(_field('Opening balance')).controller!.text,
          input,
        );
        expect(repository.writes, 0);
      }
    },
  );

  testWidgets(
    'preserves the chosen calendar date and bank digits with leading zeros',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Checking account');
      await _selectType(tester, 'Current');
      await _fill(tester, 'Bank name (optional)', '  Local Bank  ');
      for (final value in ['123', '01234', 'a012', '٠١٢٣']) {
        await _fill(tester, 'Last four digits (optional)', value);
        await _tapSave(tester);
        await tester.pumpAndSettle();
        expect(find.text('Enter exactly four digits (0–9).'), findsOneWidget);
        expect(repository.writes, 0);
      }
      await _fill(tester, 'Last four digits (optional)', '0012');

      final dateButton = find.widgetWithText(
        TextButton,
        'Opening balance date: ${DateTimeUtils.formatDate(_date)}',
      );
      await tester.ensureVisible(dateButton);
      await tester.tap(dateButton);
      await tester.pumpAndSettle();
      final picked = DateTime.utc(_date.year, _date.month, 6);
      await tester.tap(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('6'),
        ),
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(
        find.text('Opening balance date: ${DateTimeUtils.formatDate(picked)}'),
        findsOneWidget,
      );

      await _tapSave(tester);
      await tester.pumpAndSettle();
      final account = repository.accounts.single;
      expect(account.openingBalanceDate, picked);
      expect(account.bankName, 'Local Bank');
      expect(account.lastFourDigits, '0012');
      expect(find.text('•••• 0012'), findsOneWidget);
      _expectSuccessToast();
    },
  );

  testWidgets('blocks repeat taps and preserves all inputs on a failed save', (
    tester,
  ) async {
    final repository = _Repository()
      ..saveGate = Completer<void>()
      ..failSave = true;
    await _mount(tester, _container(repository: repository));
    await _openForm(tester);
    await _fill(tester, 'Account name', 'Keep my text');
    await _selectType(tester, 'Savings');
    await _fill(tester, 'Opening balance', '-1.20');
    await _fill(tester, 'Bank name (optional)', 'Keep my bank');
    await _fill(tester, 'Last four digits (optional)', '0001');
    await _tapSave(tester);
    await tester.tap(_saveButton);
    await tester.pump();

    expect(repository.writes, 1);
    expect(find.text('Saving account…'), findsOneWidget);
    expect(tester.widget<TextField>(_field('Account name')).enabled, isFalse);
    expect(
      tester.widget<TextButton>(find.byType(TextButton)).onPressed,
      isNull,
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    repository.saveGate!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Unable to save the account. Check your entries and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sensitive database details'), findsNothing);
    expect(_fieldValue(tester, 'Account name'), 'Keep my text');
    expect(_fieldValue(tester, 'Opening balance'), '-1.20');
    expect(_fieldValue(tester, 'Bank name (optional)'), 'Keep my bank');
    expect(_fieldValue(tester, 'Last four digits (optional)'), '0001');
    expect(
      tester.widget<FinanceAccountTypeTile>(_typeTile('Savings')).selected,
      isTrue,
    );
    expect(
      find.text('Opening balance date: ${DateTimeUtils.formatDate(_date)}'),
      findsOneWidget,
    );

    repository.failSave = false;
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repository.writes, 2);
    expect(repository.accounts.single.openingBalancePaise, -120);
    _expectSuccessToast();
  });

  for (final (error, message) in [
    (
      FinanceAccountValidationError.duplicateNameAndType,
      'An account with this name and type already exists.',
    ),
    (
      FinanceAccountValidationError.archivedDuplicateNameAndType,
      'An archived account has this name and type. Restore it or choose a different name or type.',
    ),
  ]) {
    testWidgets('shows ${error.name} near the name and preserves inputs', (
      tester,
    ) async {
      final repository = _Repository()..validationError = error;
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Existing bank');
      await _selectType(tester, 'Savings');
      await _fill(tester, 'Opening balance', '45.60');
      await _fill(tester, 'Bank name (optional)', 'Bank branch');
      await _fill(tester, 'Last four digits (optional)', '0012');
      await _tapSave(tester);
      await tester.pumpAndSettle();

      expect(
        tester.widget<TextField>(_field('Account name')).decoration?.errorText,
        message,
      );
      expect(_fieldValue(tester, 'Account name'), 'Existing bank');
      expect(
        tester.widget<FinanceAccountTypeTile>(_typeTile('Savings')).selected,
        isTrue,
      );
      expect(_fieldValue(tester, 'Opening balance'), '45.60');
      expect(_fieldValue(tester, 'Bank name (optional)'), 'Bank branch');
      expect(_fieldValue(tester, 'Last four digits (optional)'), '0012');
      expect(repository.accounts, isEmpty);

      if (error == FinanceAccountValidationError.duplicateNameAndType) {
        await _fill(tester, 'Account name', ' existing  BANK ');
        await tester.pumpAndSettle();
        expect(find.text(message), findsOneWidget);
        await _fill(tester, 'Account name', 'Different bank');
      } else {
        await _selectType(tester, 'Current');
      }
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      repository.validationError = null;
      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(repository.accounts.single.lastFourDigits, '0012');
      _expectSuccessToast();
    });
  }

  testWidgets(
    'revalidates a stale date and opens the picker with future dates disabled',
    (tester) async {
      final repository = _Repository();
      var now = DateTime(2026, 12, 8, 0, 5).toUtc();
      await _mount(
        tester,
        _container(repository: repository, clock: () => now),
      );
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Savings');
      await _selectType(tester, 'Savings');
      expect(find.text('Choose today or an earlier date.'), findsOneWidget);

      now = DateTime(2026, 12, 7, 23, 55).toUtc();
      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('Opening balance date cannot be in the future.'),
        findsOneWidget,
      );
      expect(repository.writes, 0);

      final date = find.widgetWithText(
        TextButton,
        'Opening balance date: 08/12/2026',
      );
      await tester.ensureVisible(date);
      await tester.tap(date);
      await tester.pumpAndSettle();
      final picker = tester.widget<DatePickerDialog>(
        find.byType(DatePickerDialog),
      );
      expect(picker.lastDate, DateTime(2026, 12, 7));
      expect(picker.initialDate, DateTime(2026, 12, 7));
      Finder tapForDay(int day) => find.descendant(
        of: find.byKey(ValueKey(DateTime(2026, 12, day))),
        matching: find.byWidgetPredicate(
          (widget) => widget is InkResponse && widget.onTap != null,
        ),
      );
      expect(tapForDay(8), findsNothing);
      expect(tapForDay(7), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(
        repository.accounts.single.openingBalanceDate,
        DateTime.utc(2026, 12, 7),
      );
      _expectSuccessToast();
    },
  );

  testWidgets('shows a repository date rejection beside the date picker', (
    tester,
  ) async {
    final repository = _Repository()
      ..validationError =
          FinanceAccountValidationError.futureOpeningBalanceDate;
    await _mount(tester, _container(repository: repository));
    await _openForm(tester);
    await _fill(tester, 'Account name', 'Kept account');
    await _selectType(tester, 'Savings');
    await _tapSave(tester);
    await tester.pumpAndSettle();

    final form = find.byType(FormField<DateTime>);
    final message = find.text('Opening balance date cannot be in the future.');
    expect(find.descendant(of: form, matching: message), findsOneWidget);
    expect(_fieldValue(tester, 'Account name'), 'Kept account');
    expect(repository.writes, 1);
    expect(repository.accounts, isEmpty);

    final date = find.descendant(of: form, matching: find.byType(TextButton));
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    repository.validationError = null;
    await _tapSave(tester);
    await tester.pumpAndSettle();
    expect(repository.accounts.single.name, 'Kept account');
    _expectSuccessToast();
  });

  testWidgets(
    'reports a committed save as success when account refresh fails',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Committed account');
      await _selectType(tester, 'Cash');
      repository.failNextRead = true;
      await _tapSave(tester);
      await tester.pumpAndSettle();

      expect(repository.accounts, hasLength(1));
      expect(find.byType(AddFinanceAccountScreen), findsNothing);
      _expectSuccessToast();
      expect(find.text('Unable to refresh accounts.'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Committed account'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Committed account'), findsOneWidget);
    },
  );

  for (final closeSession in [false, true]) {
    testWidgets(
      closeSession
          ? 'session closure suppresses late navigation and success feedback'
          : 'disposing the form during submission suppresses late feedback',
      (tester) async {
        final repository = _Repository()..saveGate = Completer<void>();
        final container = _container(repository: repository);
        await _mount(tester, container);
        await _openForm(tester);
        await _fill(tester, 'Account name', 'In flight');
        await _selectType(tester, 'Cash');
        await _tapSave(tester);
        await tester.pump();
        expect(repository.writes, 1);
        if (closeSession) {
          container.read(userSessionLifecycleProvider).beginClose();
        } else {
          await tester.pumpWidget(const SizedBox());
        }

        repository.saveGate!.complete();
        await tester.pump();
        expect(repository.accounts.single.name, 'In flight');
        expect(find.text('Account added.'), findsNothing);
        if (closeSession) {
          expect(find.byType(AddFinanceAccountScreen), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('uses the application ${mode.name} theme', (tester) async {
      await _mount(tester, _container(repository: _Repository()), mode: mode);
      await _openForm(tester);
      final context = tester.element(find.byType(AddFinanceAccountScreen));
      expect(
        Theme.of(context).brightness,
        mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
      );
      final colors = FinanceAccountFormColors.of(context);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        colors.page,
      );
      final card = tester.widget<Card>(_inPreview(find.byType(Card)));
      expect(card.clipBehavior, Clip.antiAlias);
      expect(
        _inPreview(
          find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).gradient is LinearGradient,
          ),
        ),
        findsOneWidget,
      );
      final title = tester.widget<Text>(_inPreview(find.text('Your account')));
      expect(title.style?.color, const Color(0xFFF1F4FC));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('scrolls with a keyboard inset and 2× text on a small screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 590);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await _mount(tester, _container(repository: _Repository()), textScale: 2);
    await _openForm(tester);
    await _fill(
      tester,
      'Account name',
      'A particularly long account name ' * 3,
    );
    await _selectType(tester, 'Other');
    expect(
      tester.widget<FinanceAccountTypeTile>(_typeTile('Other')).selected,
      isTrue,
    );
    await _fill(
      tester,
      'Opening balance',
      MoneyUtils.toPlainRupees(MoneyUtils.maxAbsPaise),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    tester.view.viewInsets = const FakeViewPadding(bottom: 170);
    await tester.pumpAndSettle();

    expect(_saveButton.hitTestable(), findsOneWidget);
    expect(tester.getRect(_saveButton).bottom, lessThanOrEqualTo(420));
    final amount = _inPreview(
      find.text(MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise)),
    );
    await tester.ensureVisible(amount);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(amount).maxLines, isNull);
    expect(tester.getRect(amount).right, lessThanOrEqualTo(320));
    await _setBankExpanded(tester, true);
    final lastFour = _field('Last four digits (optional)');
    await tester.ensureVisible(lastFour);
    await tester.pumpAndSettle();
    expect(lastFour.hitTestable(), findsOneWidget);
    expect(_saveButton.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'preview reacts to the name, type, signed balance and masked bank details',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      expect(_inPreview(find.text('LIFE SAARTHI')), findsOneWidget);
      expect(_inPreview(find.text('Your account')), findsOneWidget);
      expect(_inPreview(find.text('₹0.00')), findsOneWidget);

      await _fill(tester, 'Account name', '  Travel fund  ');
      await _selectType(tester, 'Wallet');
      await _fill(tester, 'Opening balance', '-1234.50');
      await _fill(tester, 'Bank name (optional)', 'Local Bank');
      await _fill(tester, 'Last four digits (optional)', '0012');
      await tester.pumpAndSettle();

      expect(_inPreview(find.text('Travel fund')), findsOneWidget);
      expect(_inPreview(find.text('Wallet')), findsOneWidget);
      expect(
        _inPreview(find.byIcon(Icons.account_balance_wallet_outlined)),
        findsOneWidget,
      );
      expect(_inPreview(find.text('-₹1,234.50')), findsOneWidget);
      expect(_inPreview(find.text('Local Bank')), findsOneWidget);
      expect(_inPreview(find.text('•••• 0012')), findsOneWidget);
      expect(repository.writes, 0);
    },
  );

  testWidgets('shows five icon tiles and announces the selected account type', (
    tester,
  ) async {
    await _mount(tester, _container(repository: _Repository()));
    await _openForm(tester);
    expect(
      tester.getTopLeft(_typeTile('Savings')).dy,
      tester.getTopLeft(_typeTile('Other')).dy,
    );
    for (final (label, icon) in [
      ('Savings', Icons.savings_outlined),
      ('Current', Icons.account_balance_outlined),
      ('Cash', Icons.payments_outlined),
      ('Wallet', Icons.account_balance_wallet_outlined),
      ('Other', Icons.credit_card_outlined),
    ]) {
      final tile = _typeTile(label);
      expect(
        find.descendant(of: tile, matching: find.byIcon(icon)),
        findsOneWidget,
      );
      await _selectType(tester, label);
      final semantics = tester.widget<Semantics>(
        find.descendant(
          of: tile,
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.label == label,
          ),
        ),
      );
      expect(semantics.properties.selected, isTrue);
      expect(
        tester
            .widgetList<FinanceAccountTypeTile>(
              find.byType(FinanceAccountTypeTile),
            )
            .where((tile) => tile.selected),
        hasLength(1),
      );
    }

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(_typeTile('Cash')).dy,
      tester.getTopLeft(_typeTile('Savings')).dy,
    );
    expect(
      tester.getTopLeft(_typeTile('Wallet')).dy,
      greaterThan(tester.getTopLeft(_typeTile('Savings')).dy),
    );
    expect(
      tester.getTopLeft(_typeTile('Other')).dy,
      tester.getTopLeft(_typeTile('Wallet')).dy,
    );
  });

  testWidgets(
    'keeps valid bank details editable and saves them while collapsed',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Reserve');
      await _selectType(tester, 'Savings');
      await _fill(tester, 'Bank name (optional)', 'Local Bank');
      await _fill(tester, 'Last four digits (optional)', '0012');
      await _setBankExpanded(tester, false);
      expect(_field('Bank name (optional)'), findsNothing);
      expect(find.text('Local Bank · •••• 0012'), findsOneWidget);

      await _setBankExpanded(tester, true);
      expect(_fieldValue(tester, 'Bank name (optional)'), 'Local Bank');
      expect(_fieldValue(tester, 'Last four digits (optional)'), '0012');
      await _setBankExpanded(tester, false);
      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(repository.accounts.single.bankName, 'Local Bank');
      expect(repository.accounts.single.lastFourDigits, '0012');
      _expectSuccessToast();
    },
  );

  testWidgets(
    'reopens collapsed bank details when validation rejects the digits',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, _container(repository: repository));
      await _openForm(tester);
      await _fill(tester, 'Account name', 'Reserve');
      await _selectType(tester, 'Savings');
      await _fill(tester, 'Last four digits (optional)', '12345');
      await _setBankExpanded(tester, false);
      expect(_field('Last four digits (optional)'), findsNothing);

      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(repository.writes, 0);
      expect(_fieldValue(tester, 'Last four digits (optional)'), '12345');
      expect(find.text('Enter exactly four digits (0–9).'), findsOneWidget);

      await _fill(tester, 'Last four digits (optional)', '0012');
      await _tapSave(tester);
      await tester.pumpAndSettle();
      expect(repository.accounts.single.lastFourDigits, '0012');
      _expectSuccessToast();
    },
  );

  testWidgets(
    'preview hides invalid or empty balances and unvalidated digits',
    (tester) async {
      await _mount(tester, _container(repository: _Repository()));
      await _openForm(tester);
      await _fill(tester, 'Last four digits (optional)', '12345');
      for (final amount in ['', '1.005', '90071992547409.92']) {
        await _fill(tester, 'Opening balance', amount);
        await tester.pumpAndSettle();
        expect(_inPreview(find.text('—')), findsOneWidget);
        expect(_inPreview(find.text('₹0.00')), findsNothing);
        expect(_inPreview(find.textContaining('12345')), findsNothing);
      }
    },
  );

  testWidgets(
    'uses zero-duration preview, selection and button transitions with reduced motion',
    (tester) async {
      await _mount(
        tester,
        _container(repository: _Repository()),
        reduceMotion: true,
      );
      await _openForm(tester);
      await _selectType(tester, 'Savings');
      final switches = tester.widgetList<AnimatedSwitcher>(
        find.descendant(
          of: find.byType(AddFinanceAccountScreen),
          matching: find.byType(AnimatedSwitcher),
        ),
      );
      expect(switches, hasLength(3));
      expect(
        switches.every((widget) => widget.duration == Duration.zero),
        isTrue,
      );
      final tileAnimation = tester.widget<AnimatedContainer>(
        find.descendant(
          of: _typeTile('Savings'),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(tileAnimation.duration, Duration.zero);
    },
  );

  test(
    'the session notifier persists exact paise without a transaction',
    () async {
      sqfliteFfiInit();
      sqflite.databaseFactory = databaseFactoryFfi;
      final directory = await Directory.systemTemp.createTemp('finance_form_');
      addTearDown(() => directory.delete(recursive: true));
      await databaseFactoryFfi.setDatabasesPath(directory.path);
      final database = DatabaseService.forUser('finance-form');
      addTearDown(database.close);
      final container = _container(database: database);
      await initialState(container);

      await container
          .read(financeAccountNotifierProvider.notifier)
          .createAccount(
            FinanceAccount(
              id: 'wallet',
              name: 'Persisted wallet',
              type: FinanceAccountType.wallet,
              openingBalancePaise: MoneyUtils.parseRupees(
                '-3.14',
                allowNegative: true,
              ),
              openingBalanceDate: _date,
              createdAt: DateTime.utc(2020),
              updatedAt: DateTime.utc(2020),
            ),
          );
      expect(
        container
            .read(financeAccountNotifierProvider)
            .activeAccounts
            .single
            .name,
        'Persisted wallet',
      );
      await database.runOperation((db) async {
        final row = (await db.query('finance_accounts')).single;
        expect(row['opening_balance_paise'], -314);
        expect(row['opening_balance_date'], FinanceDateUtils.encodeDate(_date));
        expect(row['created_at_ms'], _time.millisecondsSinceEpoch);
        expect(await db.query('finance_transactions'), isEmpty);
      });
    },
  );
}
