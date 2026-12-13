import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/app/theme/app_theme.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/core/widgets/app_toast.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_account_validation_error.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_account_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_notifier.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_account_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_accounts_screen.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_account_card.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_dashboard_colors.dart';
import 'package:life_saarthi_app/features/finance/presentation/widgets/finance_opening_balance_summary.dart';
import 'package:life_saarthi_app/features/finance/utils/money_utils.dart';

import '../../data/repositories/finance_account_repository_test.dart'
    show makeAccount;

class _ArchiveRepository extends Fake implements FinanceAccountRepository {
  _ArchiveRepository(Iterable<FinanceAccount> accounts)
    : accounts = {for (final account in accounts) account.id: account};

  final Map<String, FinanceAccount> accounts;
  final lifecycle = UserSessionLifecycle();
  final mutations = <(String, bool)>[];
  Completer<void>? writeGate;
  Object? writeError;
  bool failNextRead = false;

  @override
  bool get isSessionClosing => lifecycle.isClosing;

  @override
  Future<List<FinanceAccount>> getAccounts({
    FinanceAccountFilter filter = FinanceAccountFilter.active,
  }) async {
    if (failNextRead) {
      failNextRead = false;
      throw StateError('Simulated read failure');
    }
    return accounts.values.toList();
  }

  @override
  Future<FinanceAccount> archiveAccount(String id) => _write(id, true);

  @override
  Future<FinanceAccount> restoreAccount(String id) => _write(id, false);

  Future<FinanceAccount> _write(String id, bool archived) async {
    mutations.add((id, archived));
    await writeGate?.future;
    if (writeError case final error?) throw error;
    final original = accounts[id]!;
    final saved = original.copyWith(
      isArchived: archived,
      updatedAt: original.updatedAt.add(const Duration(milliseconds: 1)),
    );
    return accounts[id] = saved;
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _ArchiveRepository repository, {
  ThemeMode mode = ThemeMode.light,
  double textScale = 1,
}) async {
  final container = ProviderContainer.test(
    overrides: [
      financeAccountRepositoryProvider.overrideWithValue(repository),
      userSessionLifecycleProvider.overrideWithValue(repository.lifecycle),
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
        home: const FinanceAccountsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

final _cancel = find.widgetWithText(TextButton, 'Cancel');
Finder _confirm(bool archive) => find.widgetWithText(
  FilledButton,
  archive ? 'Archive Account' : 'Restore Account',
);
Finder _summary(String value) => find.descendant(
  of: find.byType(FinanceOpeningBalanceSummary),
  matching: find.text(value),
);

Finder _card(String id) => find.byKey(ValueKey(id));

Finder _menu(String id) => find.descendant(
  of: _card(id),
  matching: find.byType(PopupMenuButton<FinanceAccountAction>),
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester, String id) async {
  final menu = _menu(id);
  await tester.scrollUntilVisible(
    menu,
    180,
    scrollable: find.byType(Scrollable).first,
  );
  await _tap(tester, menu);
}

Future<void> _prompt(
  WidgetTester tester,
  String id, {
  required bool archive,
}) async {
  await _openMenu(tester, id);
  await _tap(
    tester,
    find.text(archive ? 'Archive account' : 'Restore account'),
  );
}

void _expectToast(String text) {
  expect(find.text(text), findsOneWidget);
  AppToast.dismiss();
}

void main() {
  tearDown(AppToast.dismiss);

  for (final (mode, layout) in [
    (ThemeMode.light, FinanceAccountLayout.list),
    (ThemeMode.dark, FinanceAccountLayout.grid),
  ]) {
    testWidgets(
      '${mode.name} ${layout.name} offers only available actions and cancels either confirmation',
      (tester) async {
        final repository = _ArchiveRepository([
          makeAccount('active', name: 'Pocket account'),
          makeAccount('archived', name: 'Travel account', archived: true),
        ]);
        await _mount(tester, repository, mode: mode);
        if (layout == FinanceAccountLayout.grid) {
          await _tap(tester, find.byTooltip('Grid view'));
        }
        await _openMenu(tester, 'active');
        expect(
          tester.widget<FinanceAccountCard>(_card('active')).layout,
          layout,
        );
        expect(find.byTooltip('Actions for Pocket account'), findsOneWidget);
        expect(find.text('Edit account'), findsOneWidget);
        expect(find.text('Archive account'), findsOneWidget);
        expect(find.byIcon(Icons.archive_outlined), findsOneWidget);
        expect(find.text('Restore account'), findsNothing);
        expect(
          find.byType(PopupMenuItem<FinanceAccountAction>),
          findsNWidgets(2),
        );
        await _tap(tester, find.text('Archive account'));
        final dialog = find.byType(AlertDialog);
        expect(
          tester.widget<AlertDialog>(dialog).backgroundColor,
          FinanceDashboardColors.of(tester.element(dialog)).surface,
        );
        expect(
          find.descendant(of: dialog, matching: find.text('Pocket account')),
          findsOneWidget,
        );
        expect(find.textContaining('will move to Archived'), findsOneWidget);
        expect(
          find.textContaining('financial history is preserved'),
          findsOneWidget,
        );
        expect(
          find.textContaining('summary will exclude this account'),
          findsOneWidget,
        );
        await _tap(tester, _cancel);
        expect(repository.mutations, isEmpty);

        await _tap(tester, find.text('Archived (1)'));
        await _openMenu(tester, 'archived');
        expect(
          tester.widget<FinanceAccountCard>(_card('archived')).layout,
          layout,
        );
        expect(find.text('Edit account'), findsNothing);
        expect(find.text('Archive account'), findsNothing);
        expect(find.text('Restore account'), findsOneWidget);
        expect(find.byIcon(Icons.unarchive_outlined), findsOneWidget);
        expect(
          find.byType(PopupMenuItem<FinanceAccountAction>),
          findsOneWidget,
        );
        await _tap(tester, find.text('Restore account'));
        expect(
          find.descendant(of: dialog, matching: find.text('Travel account')),
          findsOneWidget,
        );
        expect(find.textContaining('will move to Active'), findsOneWidget);
        expect(
          find.textContaining('summary will include this account'),
          findsOneWidget,
        );
        await _tap(tester, _cancel);
        expect(repository.mutations, isEmpty);
        expect(repository.accounts['archived']!.isArchived, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('archive and restore update counts and exact signed balances', (
    tester,
  ) async {
    final repository = _ArchiveRepository([
      makeAccount('duplicate-1', name: 'City Bank', balance: 800),
      makeAccount('duplicate-2', name: 'City Bank', balance: 500),
      makeAccount('debt', name: 'Debt', balance: -1801),
      makeAccount('zero', name: 'Cash', balance: 0),
    ]);
    await _mount(tester, repository);
    expect(_summary('-₹5.01'), findsOneWidget);
    expect(_summary('Active accounts: 4'), findsOneWidget);
    await _prompt(tester, 'debt', archive: true);
    await _tap(tester, _confirm(true));
    await tester.scrollUntilVisible(_summary('₹13.00'), -100);
    expect(_summary('₹13.00'), findsOneWidget);
    expect(_summary('Active accounts: 3'), findsOneWidget);
    expect(_summary('Archived accounts: 1'), findsOneWidget);
    _expectToast('Account archived.');
    await _tap(tester, find.text('Archived (1)'));
    expect(_card('debt'), findsOneWidget);
    await _prompt(tester, 'debt', archive: false);
    await _tap(tester, _confirm(false));
    expect(_summary('-₹5.01'), findsOneWidget);
    expect(_summary('Active accounts: 4'), findsOneWidget);
    expect(_summary('Archived accounts: 0'), findsOneWidget);
    expect(find.text('No archived accounts'), findsOneWidget);
    _expectToast('Account restored.');
    expect(repository.mutations, [('debt', true), ('debt', false)]);
  });

  testWidgets(
    'archiving and restoring reactively clears and reinstates aggregate overflow',
    (tester) async {
      final repository = _ArchiveRepository([
        makeAccount(
          'maximum',
          name: 'Maximum',
          balance: MoneyUtils.maxAbsPaise,
        ),
        makeAccount('extra', name: 'Extra paise', balance: 1),
      ]);
      await _mount(tester, repository);
      expect(_summary('Total unavailable'), findsOneWidget);
      await _prompt(tester, 'extra', archive: true);
      await _tap(tester, _confirm(true));
      expect(
        _summary(MoneyUtils.formatPaise(MoneyUtils.maxAbsPaise)),
        findsOneWidget,
      );
      expect(_summary('Total unavailable'), findsNothing);
      _expectToast('Account archived.');
      await _tap(tester, find.text('Archived (1)'));
      await _prompt(tester, 'extra', archive: false);
      await _tap(tester, _confirm(false));
      expect(_summary('Total unavailable'), findsOneWidget);
      _expectToast('Account restored.');
    },
  );

  testWidgets(
    'a restore conflict preserves the archived record and gives a next step',
    (tester) async {
      final archived = makeAccount('legacy', name: 'City Bank', archived: true);
      final repository = _ArchiveRepository([
        makeAccount('active', name: 'city   bank'),
        archived,
      ])..writeError = FinanceAccountValidationError.duplicateNameAndType;
      await _mount(tester, repository);
      await _tap(tester, find.text('Archived (1)'));
      await _prompt(tester, 'legacy', archive: false);
      await _tap(tester, _confirm(false));
      expect(repository.accounts['legacy']!.toMap(), archived.toMap());
      expect(_summary('Archived accounts: 1'), findsOneWidget);
      expect(_summary('Active accounts: 1'), findsOneWidget);
      expect(
        find.textContaining('Rename or archive that account'),
        findsOneWidget,
      );
      expect(_card('legacy'), findsOneWidget);
      expect(find.text('Account restored.'), findsNothing);
      AppToast.dismiss();

      repository.writeError = StateError('Private SQLite diagnostic');
      await _prompt(tester, 'legacy', archive: false);
      await _tap(tester, _confirm(false));
      expect(
        find.text(
          'Unable to restore the account. Refresh accounts or try again.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Private SQLite'), findsNothing);
      expect(repository.accounts['legacy']!.isArchived, isTrue);
      AppToast.dismiss();
    },
  );

  testWidgets(
    'shows progress, prevents overlapping actions and preserves a committed archive after refresh failure',
    (tester) async {
      final repository = _ArchiveRepository([
        makeAccount('first', name: 'First'),
        makeAccount('second', name: 'Second'),
      ])..writeGate = Completer<void>();
      await _mount(tester, repository);
      await _prompt(tester, 'first', archive: true);
      await tester.tap(_confirm(true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Saving account changes…'), findsOneWidget);
      final menu = tester.widget<PopupMenuButton<FinanceAccountAction>>(
        _menu('second'),
      );
      expect(menu.enabled, isFalse);
      expect(repository.mutations, [('first', true)]);
      repository.failNextRead = true;
      repository.writeGate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Unable to refresh accounts.'), findsOneWidget);
      expect(_summary('Active accounts: 1'), findsOneWidget);
      expect(_summary('Archived accounts: 1'), findsOneWidget);
      expect(_card('second'), findsOneWidget);
      _expectToast('Account archived.');
    },
  );

  testWidgets(
    'rejects confirmation for a snapshot changed while the dialog is open',
    (tester) async {
      final original = makeAccount('changed');
      final repository = _ArchiveRepository([original]);
      final container = await _mount(tester, repository);
      await _prompt(tester, 'changed', archive: true);
      repository.accounts['changed'] = original.copyWith(
        name: 'Updated account',
        updatedAt: original.updatedAt.add(const Duration(milliseconds: 1)),
      );
      await container.read(financeAccountNotifierProvider.notifier).refresh();
      await tester.pumpAndSettle();
      await _tap(tester, _confirm(true));
      expect(repository.mutations, isEmpty);
      expect(
        find.textContaining('changed while the confirmation was open'),
        findsOneWidget,
      );
      AppToast.dismiss();
    },
  );

  testWidgets(
    'session closure blocks a confirmation and suppresses feedback for an accepted write',
    (tester) async {
      final initial = _ArchiveRepository([makeAccount('pending')]);
      await _mount(tester, initial);
      await _prompt(tester, 'pending', archive: true);
      initial.lifecycle.beginClose();
      await _tap(tester, _confirm(true));
      expect(initial.mutations, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());

      final repository = _ArchiveRepository([
        makeAccount('accepted', archived: true),
      ])..writeGate = Completer<void>();
      await _mount(tester, repository);
      await _tap(tester, find.text('Archived (1)'));
      await _prompt(tester, 'accepted', archive: false);
      await tester.tap(_confirm(false));
      await tester.pump();
      expect(repository.mutations, [('accepted', false)]);
      repository.lifecycle.beginClose();
      repository.writeGate!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.accounts['accepted']!.isArchived, isFalse);
      expect(find.text('Account restored.'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );

  for (final (archive, viewport, bottom) in [
    (true, const Size(480, 230), 48.0),
    (false, const Size(320, 560), 24.0),
  ]) {
    testWidgets(
      '${archive ? 'archive' : 'restore'} dialog actions fit a ${viewport.width} viewport at 2× text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = viewport;
        final insets = FakeViewPadding(
          left: 24,
          top: 16,
          right: 28,
          bottom: bottom,
        );
        tester.view.padding = insets;
        tester.view.viewPadding = insets;
        addTearDown(tester.view.reset);
        final repository = _ArchiveRepository([
          makeAccount(
            'accessible',
            name: 'Emergency savings account',
            archived: !archive,
          ),
        ]);
        await _mount(tester, repository, textScale: 2, mode: ThemeMode.dark);
        if (!archive) {
          final archivedFilter = find.text('Archived (1)');
          await tester.scrollUntilVisible(archivedFilter, 160);
          await _tap(tester, archivedFilter);
        }
        await _prompt(tester, 'accessible', archive: archive);
        for (final target in [_cancel, _confirm(archive)]) {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          expect(target.hitTestable(), findsOneWidget);
          final rect = tester.getRect(target);
          expect(rect.left, greaterThanOrEqualTo(insets.left));
          expect(rect.right, lessThanOrEqualTo(viewport.width - insets.right));
          expect(
            rect.bottom,
            lessThanOrEqualTo(viewport.height - insets.bottom),
          );
        }
        await tester.tap(_confirm(archive));
        await tester.pumpAndSettle();
        expect(repository.accounts['accessible']!.isArchived, archive);
        expect(tester.takeException(), isNull);
        _expectToast(archive ? 'Account archived.' : 'Account restored.');
      },
    );
  }
}
