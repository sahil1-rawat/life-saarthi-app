import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/core/session/user_session_lifecycle.dart';
import 'package:life_saarthi_app/features/finance/data/models/finance_savings_goal.dart';
import 'package:life_saarthi_app/features/finance/data/repositories/finance_savings_repository.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_savings_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/providers/finance_transaction_repository_provider.dart';
import 'package:life_saarthi_app/features/finance/presentation/screens/finance_savings_goals_screen.dart';

final _today = DateTime(2026, 12, 13, 12);

class _Savings extends Fake implements FinanceSavingsRepository {
  FinanceSavingsGoal? goal;
  final older = Completer<FinanceSavingsPage>();
  @override
  Future<FinanceSavingsPage> getEvents(
    String goalId, {
    FinanceSavingsCursor? after,
    int limit = 50,
  }) async {
    if (after != null) return older.future;
    return (
      entries: [
        FinanceSavingsEvent(
          id: 'first',
          goalId: goalId,
          type: FinanceSavingsEventType.contribution,
          deltaPaise: 200,
          recordedAt: _today,
        ),
      ],
      next: (recordedAtMs: _today.millisecondsSinceEpoch, id: 'first'),
    );
  }

  int reads = 0;
  final createIds = <String>[];
  Completer<void>? commit;
  bool failCreate = false;
  bool failReadAfterCreate = false;

  @override
  Future<List<FinanceSavingsProgress>> getGoals() async {
    reads++;
    if (failReadAfterCreate && goal != null) {
      throw StateError('Injected read failure');
    }
    return [if (goal case final value?) await getProgress(value.id)];
  }

  @override
  Future<FinanceSavingsGoal> createGoal({
    required String id,
    required String name,
    required int targetPaise,
    DateTime? targetDate,
  }) async {
    createIds.add(id);
    await commit?.future;
    if (failCreate) throw StateError('Injected save failure');
    return goal = FinanceSavingsGoal(
      id: id,
      name: name,
      targetPaise: targetPaise,
      targetDate: targetDate,
      isArchived: false,
      createdAt: _today,
      updatedAt: _today,
    );
  }

  @override
  Future<FinanceSavingsProgress> getProgress(String goalId) async =>
      FinanceSavingsProgress(goal: goal!, allocatedPaise: BigInt.from(200));
}

Future<void> _mount(
  WidgetTester tester,
  _Savings repo, {
  Key? key,
  bool compact = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: key,
      overrides: [
        financeSavingsRepositoryProvider.overrideWithValue(repo),
        userSessionLifecycleProvider.overrideWithValue(UserSessionLifecycle()),
        financeTransactionClockProvider.overrideWithValue(() => _today),
      ],
      child: MaterialApp(
        theme: compact ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(compact ? 2 : 1)),
          child: child!,
        ),
        home: const FinanceSavingsGoalsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String label, String value) async {
  final finder = _field(label);
  await tester.ensureVisible(finder);
  await tester.enterText(finder, value);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loading older allocations keeps existing event bounds', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(700, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Savings();
    await repo.createGoal(id: 'a', name: 'Trip', targetPaise: 500);
    await _mount(tester, repo);
    await _tap(tester, find.text('Trip'));
    final event = find.textContaining('+₹2.00');
    final before = tester.getRect(event);
    await tester.tap(find.text('Load older events'));
    await tester.pump();
    expect(tester.getRect(event), before);
    repo.older.complete((entries: <FinanceSavingsEvent>[], next: null));
    await tester.pumpAndSettle();
    expect(tester.getRect(event), before);
  });
  testWidgets(
    'discard, save errors, and committed read failures keep writes and reads separate',
    (tester) async {
      final repo = _Savings()..failCreate = true;
      await _mount(tester, repo);
      await _tap(tester, find.text('Add goal'));
      final reads = repo.reads;
      await _enter(tester, 'Goal name', 'Emergency fund');
      await _enter(tester, 'Target (₹)', '8.15');
      expect(repo.reads, reads);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Keep editing'));
      expect(
        tester.widget<TextField>(_field('Goal name')).controller!.text,
        'Emergency fund',
      );

      final save = find.text('Save goal');
      repo.commit = Completer<void>();
      await tester.tap(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repo.createIds, hasLength(1));
      repo.commit!.complete();
      await tester.pumpAndSettle();
      expect(
        find.text('Could not save the savings changes. Try again.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(_field('Target (₹)')).controller!.text,
        '8.15',
      );
      repo.failCreate = false;
      repo.failReadAfterCreate = true;
      await _tap(tester, save);
      expect(repo.createIds, [repo.createIds.first, repo.createIds.first]);
      expect(find.text('Savings goal added.'), findsOneWidget);
      expect(find.text('Could not load savings goals.'), findsOneWidget);
      repo.failReadAfterCreate = false;
      await _tap(tester, find.text('Retry'));
      expect(find.text('Emergency fund'), findsOneWidget);
      expect(repo.goal!.targetPaise, 815);
      expect(repo.createIds, hasLength(2));
    },
  );

  testWidgets(
    'savings form is usable with keyboard, landscape, large text and a replacement session',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(640, 320);
      tester.view.padding = const FakeViewPadding(
        left: 14,
        right: 14,
        bottom: 12,
      );
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewInsets);
      final original = _Savings();
      await _mount(
        tester,
        original,
        compact: true,
        key: const ValueKey('first'),
      );
      await _tap(tester, find.text('Add goal'));
      await _enter(tester, 'Goal name', 'Private account savings');
      await _enter(tester, 'Target (₹)', '1.01');
      tester.view.viewInsets = const FakeViewPadding(bottom: 110);
      await tester.pumpAndSettle();

      final save = find.text('Save goal');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);
      expect(tester.getBottomRight(save).dy, lessThan(210));
      expect(tester.takeException(), isNull);
      original.commit = Completer<void>();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(original.createIds, hasLength(1));
      final replacement = _Savings();
      await _mount(
        tester,
        replacement,
        compact: true,
        key: const ValueKey('second'),
      );
      original.commit!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Private account savings'), findsNothing);
      expect(find.text('Savings goal added.'), findsNothing);
      expect(replacement.createIds, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
