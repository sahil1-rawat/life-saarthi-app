import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_update_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_enums.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/edit_finance_account_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_form_colors.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_preview.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_type_tile.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_opening_balance_summary.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

final _now = DateTime(2026, 12, 8, 12);
const _id = 'savings-account';
const _bankName = 'Bank name (optional)';
const _digits = 'Last four digits (optional)';

class _Repository extends Fake implements FinanceAccountRepository {
  _Repository() : account = makeAccount(_id, name: 'Savings Reserve');

  FinanceAccount? account;
  FinanceAccount? firstListSnapshot;
  Completer<FinanceAccount?>? accountGate;
  Completer<bool>? historyGate;
  Completer<void>? updateGate;
  FinanceAccount? submitted;
  Object? updateError;
  bool failLookup = false;
  bool failHistory = false;
  bool failNextList = false;
  bool history = false;
  int updates = 0;

  @override
  bool get isSessionClosing => false;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    if (failNextList) {
      failNextList = false;
      throw StateError('Read failure');
    }
    final value = firstListSnapshot ?? account;
    firstListSnapshot = null;
    return [?value];
  }

  @override
  Future<FinanceAccount?> getAccountById(String id) async {
    if (failLookup) throw StateError('Lookup failure');
    final gate = accountGate;
    if (gate != null) return gate.future;
    return account?.id == id ? account : null;
  }

  @override
  Future<bool> hasTransactions(String id) async {
    if (failHistory) throw StateError('History failure');
    final gate = historyGate;
    return gate != null ? gate.future : history;
  }

  @override
  Future<FinanceAccount> updateAccount(FinanceAccount draft) async {
    updates++;
    submitted = draft;
    await updateGate?.future;
    final current = account!;
    if (draft.updatedAt != current.updatedAt) {
      throw FinanceAccountUpdateError(FinanceAccountUpdateIssue.stale);
    }
    if (history &&
        (draft.openingBalancePaise != current.openingBalancePaise ||
            draft.openingBalanceDate != current.openingBalanceDate)) {
      throw FinanceAccountUpdateError(
        FinanceAccountUpdateIssue.openingProtected,
      );
    }
    if (updateError case final error?) throw error;
    final saved = draft.copyWith(
      updatedAt: current.updatedAt.add(const Duration(milliseconds: 1)),
    );
    account = saved;
    return saved;
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Repository repository, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
  DateTime Function()? clock,
  bool direct = false,
}) async {
  final container = ProviderContainer.test(
    overrides: [
      financeAccountRepositoryProvider.overrideWithValue(repository),
      financeAccountClockProvider.overrideWithValue(clock ?? () => _now),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: direct
            ? Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) =>
                            const EditFinanceAccountScreen(accountId: _id),
                      ),
                    ),
                    child: const Text('Open edit'),
                  ),
                ),
              )
            : const FinanceAccountsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Finder _previewText(String value) => find.descendant(
  of: find.byType(FinanceAccountPreview),
  matching: find.text(value),
);

final _save = find.widgetWithText(FilledButton, 'Save Changes');
final _date = find.ancestor(
  of: find.textContaining('Opening balance date:'),
  matching: find.byType(TextButton),
);

bool _saveEnabled(WidgetTester tester) =>
    tester.widget<FilledButton>(_save).onPressed != null;

bool _amountEnabled(WidgetTester tester) =>
    tester.widget<TextField>(_field('Opening balance')).enabled!;

void _expectUpdated() {
  expect(find.text('Account updated.'), findsOneWidget);
  AppToast.dismiss();
}

String _value(WidgetTester tester, String label) =>
    tester.widget<TextField>(_field(label)).controller!.text;

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _edit(
  WidgetTester tester, {
  String name = 'Savings Reserve',
}) async {
  final target = find.byTooltip('Actions for $name');
  await tester.scrollUntilVisible(target, 160);
  await _tap(tester, target);
  await _tap(tester, find.text('Edit account'));
}

Future<void> _fill(WidgetTester tester, String label, String value) async {
  final field = _field(label);
  await tester.ensureVisible(field);
  await tester.enterText(field, value);
  await tester.pumpAndSettle();
}

Future<void> _bank(WidgetTester tester) =>
    _tap(tester, find.widgetWithText(InkWell, 'Bank details'));

Future<void> _chooseDate(WidgetTester tester, String day) async {
  await _tap(tester, _date);
  final calendar = find.byType(DatePickerDialog);
  await _tap(tester, find.descendant(of: calendar, matching: find.text(day)));
  await _tap(tester, find.widgetWithText(TextButton, 'OK'));
}

void _viewport(WidgetTester tester, Size size, {double keyboard = 0}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = const FakeViewPadding(
    left: 20,
    top: 16,
    right: 24,
    bottom: 48,
  );
  tester.view.padding = FakeViewPadding(
    left: 20,
    top: 16,
    right: 24,
    bottom: math.max(0, 48 - keyboard),
  );
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  addTearDown(tester.view.reset);
}

void main() {
  tearDown(AppToast.dismiss);

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets(
      'opens from ${mode == ThemeMode.light ? 'List' : 'Grid'} with the latest data and shared ${mode.name} styling',
      (tester) async {
        final repository = _Repository();
        final original = repository.account!;
        repository.firstListSnapshot = original;
        repository.account = original.copyWith(
          name: 'Latest Reserve',
          type: FinanceAccountType.wallet,
          bankName: 'Latest Bank',
          lastFourDigits: '0012',
          openingBalancePaise: 123456,
        );
        await _mount(tester, repository, mode: mode);
        if (mode == ThemeMode.dark) {
          await _tap(tester, find.byTooltip('Grid view'));
        }
        await _edit(tester);

        expect(find.byType(EditFinanceAccountScreen), findsOneWidget);
        expect(find.text('Edit Account'), findsOneWidget);
        expect(_value(tester, 'Account name'), 'Latest Reserve');
        expect(_value(tester, 'Opening balance'), '1234.56');
        expect(find.text('Opening balance date: 07/12/2026'), findsOneWidget);
        expect(_previewText('LIFE SAARTHI'), findsOneWidget);
        expect(_previewText('Wallet'), findsOneWidget);
        expect(_previewText('₹1,234.56'), findsOneWidget);
        expect(_previewText('Latest Bank'), findsOneWidget);
        expect(_previewText('•••• 0012'), findsOneWidget);
        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          scaffold.backgroundColor,
          FinanceAccountFormColors.of(
            tester.element(find.byType(FinanceAccountPreview)),
          ).page,
        );
        final gradient = find.descendant(
          of: find.byType(FinanceAccountPreview),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.decoration is BoxDecoration &&
                (widget.decoration as BoxDecoration).gradient is LinearGradient,
          ),
        );
        expect(gradient, findsOneWidget);
        expect(_field(_bankName), findsNothing);
        await _bank(tester);
        expect(_value(tester, _bankName), 'Latest Bank');
        expect(_value(tester, _digits), '0012');
        expect(_saveEnabled(tester), isFalse);
        for (final invalid in ['1,234.560', '90071992547409.92']) {
          await _fill(tester, 'Opening balance', invalid);
          expect(_saveEnabled(tester), isFalse);
          expect(_previewText('—'), findsOneWidget);
        }
        await _fill(tester, 'Opening balance', '1,234.56');
        expect(_saveEnabled(tester), isFalse);
        await _tap(tester, find.byTooltip('Back'));
        expect(find.text('Discard changes?'), findsNothing);
        expect(repository.updates, 0);
      },
    );
  }

  testWidgets('edits name, type and opening details and updates the summary', (
    tester,
  ) async {
    final repository = _Repository();
    final original = repository.account!;
    await _mount(tester, repository);
    await _edit(tester);
    await _fill(tester, 'Account name', '  Daily spending  ');
    await _tap(tester, find.widgetWithText(FinanceAccountTypeTile, 'Current'));
    await _fill(tester, 'Opening balance', '-125.05');
    await _chooseDate(tester, '5');
    expect(_previewText('Daily spending'), findsOneWidget);
    expect(_previewText('Current'), findsOneWidget);
    expect(_previewText('-₹125.05'), findsOneWidget);
    expect(find.text('Opening balance date: 05/12/2026'), findsOneWidget);
    await _tap(tester, _save);
    final submitted = repository.submitted!;
    expect(submitted.id, original.id);
    expect(submitted.currency, original.currency);
    expect(submitted.createdAt, original.createdAt);
    expect(submitted.updatedAt, original.updatedAt);
    expect(submitted.isArchived, original.isArchived);
    expect(repository.account!.name, 'Daily spending');
    expect(repository.account!.type, FinanceAccountType.current);
    expect(repository.account!.openingBalancePaise, -12505);
    expect(repository.account!.openingBalanceDate, DateTime.utc(2026, 12, 5));
    expect(repository.account!.lastFourDigits, '0123');
    expect(find.byType(FinanceAccountsScreen), findsOneWidget);
    expect(find.text('Discard changes?'), findsNothing);
    _expectUpdated();
    expect(
      find.descendant(
        of: find.byType(FinanceOpeningBalanceSummary),
        matching: find.text('-₹125.05'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('locks opening fields while checking history and after failure', (
    tester,
  ) async {
    final repository = _Repository()..historyGate = Completer<bool>();
    await _mount(tester, repository);
    await _edit(tester);
    expect(find.text('Checking transaction history'), findsOneWidget);
    expect(_amountEnabled(tester), isFalse);
    expect(tester.widget<TextButton>(_date).onPressed, isNull);
    repository.historyGate!.completeError(StateError('History failure'));
    await tester.pumpAndSettle();
    expect(find.text('Unable to check transaction history'), findsOneWidget);
    expect(_amountEnabled(tester), isFalse);
    expect(tester.widget<TextButton>(_date).onPressed, isNull);
    repository.historyGate = null;
    repository.history = true;
    await _tap(tester, find.widgetWithText(TextButton, 'Retry history check'));
    expect(find.text('Opening balance protected'), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsNWidgets(2));
    await _fill(tester, 'Account name', 'Reserve with history');
    await _tap(tester, _save);
    expect(repository.account!.name, 'Reserve with history');
    expect(repository.account!.openingBalancePaise, 100000);
    _expectUpdated();
  });

  testWidgets(
    'transaction history added before save protects the stored opening details',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, repository);
      await _edit(tester);
      await _fill(tester, 'Account name', 'Keep this edit');
      await _fill(tester, 'Opening balance', '2200.01');
      await _chooseDate(tester, '4');
      repository.history = true;
      await _tap(tester, _save);
      expect(repository.account!.openingBalancePaise, 100000);
      expect(repository.account!.openingBalanceDate, DateTime.utc(2026, 12, 7));
      expect(_value(tester, 'Opening balance'), '2200.01');
      expect(_value(tester, 'Account name'), 'Keep this edit');
      expect(find.text('Opening balance protected'), findsOneWidget);
      expect(_amountEnabled(tester), isFalse);
      expect(_saveEnabled(tester), isFalse);
      await _tap(
        tester,
        find.widgetWithText(TextButton, 'Use saved opening details'),
      );
      expect(_value(tester, 'Opening balance'), '1000.00');
      expect(find.text('Opening balance date: 07/12/2026'), findsOneWidget);
      await _tap(tester, _save);
      expect(repository.account!.name, 'Keep this edit');
      expect(repository.updates, 2);
      _expectUpdated();
    },
  );

  testWidgets('preserves stale edits until a confirmed reload succeeds', (
    tester,
  ) async {
    final repository = _Repository();
    await _mount(tester, repository);
    await _edit(tester);
    await _fill(tester, 'Account name', 'My unsaved name');
    await _chooseDate(tester, '5');
    final latest = repository.account!.copyWith(
      name: 'Concurrent edit',
      type: FinanceAccountType.cash,
      openingBalanceDate: DateTime.utc(2026, 12, 6),
      updatedAt: _now.toUtc(),
    );
    repository.account = latest;
    await _tap(tester, _save);
    expect(find.text('Account changed'), findsOneWidget);
    expect(_value(tester, 'Account name'), 'My unsaved name');
    expect(identical(repository.account, latest), isTrue);
    expect(_saveEnabled(tester), isFalse);
    final reload = find.widgetWithText(TextButton, 'Reload account');
    await _tap(tester, reload);
    await _tap(tester, find.widgetWithText(TextButton, 'Keep editing'));
    expect(_value(tester, 'Account name'), 'My unsaved name');
    repository.failLookup = true;
    await _tap(tester, reload);
    await _tap(tester, find.widgetWithText(FilledButton, 'Discard and reload'));
    expect(find.text('Unable to load account'), findsOneWidget);
    expect(_value(tester, 'Account name'), 'My unsaved name');
    repository.failLookup = false;
    await _tap(tester, find.widgetWithText(TextButton, 'Try again'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Discard and reload'));
    expect(_value(tester, 'Account name'), 'Concurrent edit');
    expect(find.text('Opening balance date: 06/12/2026'), findsOneWidget);
    expect(_previewText('Cash'), findsOneWidget);
    expect(
      tester
          .widget<FinanceAccountTypeTile>(
            find.widgetWithText(FinanceAccountTypeTile, 'Cash'),
          )
          .selected,
      isTrue,
    );
    expect(_saveEnabled(tester), isFalse);
    expect(repository.updates, 1);
  });

  testWidgets('handles loading, missing, and archived accounts by ID', (
    tester,
  ) async {
    final repository = _Repository()
      ..accountGate = Completer<FinanceAccount?>();
    await _mount(tester, repository, direct: true);
    await tester.tap(find.text('Open edit'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.bySemanticsLabel('Loading account'), findsOneWidget);
    expect(_save, findsNothing);
    repository.accountGate!.complete(null);
    await tester.pumpAndSettle();
    expect(find.text('Account unavailable'), findsOneWidget);
    repository.accountGate = null;
    repository.account = repository.account!.copyWith(isArchived: true);
    final reload = find.widgetWithText(TextButton, 'Reload account');
    await _tap(tester, reload);
    expect(find.text('Restore this account before editing.'), findsOneWidget);
    expect(_field('Account name'), findsNothing);
    repository.account = repository.account!.copyWith(isArchived: false);
    await _tap(tester, reload);
    expect(_value(tester, 'Account name'), 'Savings Reserve');
    expect(repository.updates, 0);
  });

  testWidgets('only active accounts expose edit actions', (tester) async {
    final repository = _Repository();
    repository.account = repository.account!.copyWith(isArchived: true);
    await _mount(tester, repository);
    final archived = find.text('Archived (1)');
    await tester.scrollUntilVisible(archived, 150);
    await _tap(tester, archived);
    expect(find.text('Savings Reserve'), findsOneWidget);
    final actions = find.byTooltip('Actions for Savings Reserve');
    await tester.scrollUntilVisible(actions, 160);
    await _tap(tester, actions);
    expect(find.text('Restore account'), findsOneWidget);
    expect(find.text('Edit account'), findsNothing);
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
    testWidgets('shows ${error.name} next to the name and keeps the draft', (
      tester,
    ) async {
      final repository = _Repository()..updateError = error;
      await _mount(tester, repository);
      await _edit(tester);
      await _fill(tester, 'Account name', '  an Existing    Account ');
      await _tap(tester, find.widgetWithText(FinanceAccountTypeTile, 'Other'));
      await _tap(tester, _save);
      expect(find.text(message), findsOneWidget);
      expect(_value(tester, 'Account name'), '  an Existing    Account ');
      expect(_previewText('Other'), findsOneWidget);
      expect(_saveEnabled(tester), isFalse);
      repository.updateError = null;
      await _fill(tester, 'Account name', 'Distinct account');
      await _tap(tester, _save);
      expect(repository.account!.name, 'Distinct account');
      _expectUpdated();
    });
  }

  testWidgets(
    'preserves a legacy future date and rejects a newly invalid date',
    (tester) async {
      final repository = _Repository();
      final legacy = DateTime.utc(2026, 12, 9);
      repository.account = repository.account!.copyWith(
        openingBalanceDate: legacy,
      );
      var clock = _now;
      await _mount(tester, repository, clock: () => clock);
      await _edit(tester);
      await _fill(tester, 'Account name', 'Corrected legacy name');
      await _tap(tester, _save);
      expect(repository.account!.openingBalanceDate, legacy);

      AppToast.dismiss();
      await tester.pumpAndSettle();
      await _edit(tester, name: 'Corrected legacy name');
      await _chooseDate(tester, '7');
      clock = DateTime(2026, 12, 6, 12);
      await _tap(tester, _save);
      expect(
        find.text('Opening balance date cannot be in the future.'),
        findsOneWidget,
      );
      expect(repository.updates, 1);
      expect(_saveEnabled(tester), isFalse);
      await _chooseDate(tester, '6');
      await _tap(tester, _save);
      expect(repository.account!.openingBalanceDate, DateTime.utc(2026, 12, 6));
      _expectUpdated();
    },
  );

  testWidgets(
    'keeps digits visible during correction and clears optional values',
    (tester) async {
      final repository = _Repository();
      await _mount(tester, repository);
      await _edit(tester);
      await _bank(tester);
      await _fill(tester, _digits, '0015');
      await _bank(tester);
      expect(_field(_digits), findsNothing);
      expect(_previewText('•••• 0015'), findsOneWidget);
      await _bank(tester);
      expect(_value(tester, _digits), '0015');
      await _fill(tester, _digits, '12345');
      await _bank(tester);
      expect(_field(_digits), findsOneWidget);
      expect(find.text('Enter exactly four digits (0–9).'), findsOneWidget);
      expect(_saveEnabled(tester), isFalse);
      await _fill(tester, _digits, '');
      await _fill(tester, _bankName, '');
      await _bank(tester);
      expect(_field(_digits), findsNothing);
      expect(_saveEnabled(tester), isTrue);
      await _tap(tester, _save);
      expect(repository.account!.bankName, isNull);
      expect(repository.account!.lastFourDigits, isNull);
      _expectUpdated();
    },
  );

  testWidgets('header and Android Back offer the same discard decision', (
    tester,
  ) async {
    final repository = _Repository();
    await _mount(tester, repository);
    await _edit(tester);
    await _fill(tester, 'Account name', 'Unsaved changes');
    await _tap(tester, find.byTooltip('Back'));
    expect(find.text('Discard changes?'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Keep editing'));
    expect(_value(tester, 'Account name'), 'Unsaved changes');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _tap(tester, find.widgetWithText(FilledButton, 'Discard changes'));
    expect(find.byType(EditFinanceAccountScreen), findsNothing);
    expect(repository.account!.name, 'Savings Reserve');
    expect(repository.updates, 0);
  });

  testWidgets(
    'blocks duplicate saves and retains the draft after an update failure',
    (tester) async {
      final repository = _Repository()
        ..updateGate = Completer<void>()
        ..updateError = StateError('Private diagnostic detail');
      await _mount(tester, repository);
      await _edit(tester);
      await _fill(tester, 'Account name', 'Retry this edit');
      await tester.tap(_save);
      await tester.tap(_save);
      await tester.pump();
      expect(repository.updates, 1);
      expect(find.bySemanticsLabel('Saving account'), findsOneWidget);
      expect(tester.widget<TextField>(_field('Account name')).enabled, isFalse);
      repository.updateGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Unable to save account changes'), findsOneWidget);
      expect(find.text('Private diagnostic detail'), findsNothing);
      expect(_value(tester, 'Account name'), 'Retry this edit');
      repository.updateError = null;
      repository.failNextList = true;
      await _tap(tester, _save);
      expect(repository.updates, 2);
      expect(find.text('Retry this edit'), findsOneWidget);
      expect(find.text('Unable to refresh accounts.'), findsOneWidget);
      _expectUpdated();
      expect(find.byType(EditFinanceAccountScreen), findsNothing);
    },
  );

  for (final closeSession in [false, true]) {
    testWidgets(
      '${closeSession ? 'session closure' : 'widget disposal'} suppresses late save navigation and feedback',
      (tester) async {
        final repository = _Repository()..updateGate = Completer<void>();
        final container = await _mount(tester, repository);
        await _edit(tester);
        await _fill(tester, 'Account name', 'Accepted before closing');
        await tester.tap(_save);
        await tester.pump();
        expect(repository.updates, 1);
        if (closeSession) {
          container.read(userSessionLifecycleProvider).beginClose();
        } else {
          await tester.pumpWidget(const SizedBox.shrink());
        }
        repository.updateGate!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(repository.account!.name, 'Accepted before closing');
        expect(find.text('Account updated.'), findsNothing);
        expect(
          find.byType(EditFinanceAccountScreen),
          closeSession ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'keeps the edit action usable at 320 pixels, 2× text and with insets',
    (tester) async {
      final repository = _Repository();
      _viewport(tester, const Size(320, 580));
      await _mount(tester, repository, textScale: 2, mode: ThemeMode.dark);
      await _edit(tester);
      await _fill(tester, 'Account name', 'Updated on a small screen');
      _viewport(tester, const Size(320, 580), keyboard: 200);
      await tester.pumpAndSettle();
      expect(_save.hitTestable(), findsOneWidget);
      expect(tester.getRect(_save).left, greaterThanOrEqualTo(20));
      expect(tester.getRect(_save).right, lessThanOrEqualTo(296));
      expect(tester.getRect(_save).bottom, lessThanOrEqualTo(380));

      _viewport(tester, const Size(500, 285), keyboard: 150);
      await tester.pumpAndSettle();
      await tester.ensureVisible(_save);
      await tester.pumpAndSettle();
      expect(_save.hitTestable(), findsOneWidget);
      expect(tester.getRect(_save).bottom, lessThanOrEqualTo(135));
      await tester.tap(_save);
      await tester.pumpAndSettle();
      expect(repository.account!.name, 'Updated on a small screen');
      expect(tester.takeException(), isNull);
      _expectUpdated();
    },
  );
}
