import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_scheduler.dart';
import 'package:life_saarthi_app/features/tasks/presentation/widgets/task_sync_retry_button.dart';

Future<void> _mount(
  WidgetTester tester, {
  required Duration Function() remaining,
  required Future<void> Function() onSync,
  bool busy = false,
  bool automaticRetry = true,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: TaskSyncRetryButton(
          isSyncing: busy,
          automaticRetry: automaticRetry,
          remainingRetryDelay: remaining,
          onSync: onSync,
        ),
      ),
    ),
  );
}

Finder get _syncButton =>
    find.byWidgetPredicate((widget) => widget is FilledButton);

FilledButton _button(WidgetTester tester) =>
    tester.widget<FilledButton>(_syncButton);

void main() {
  testWidgets('ready button runs a manual sync', (tester) async {
    var calls = 0;
    await _mount(
      tester,
      remaining: () => Duration.zero,
      onSync: () async {
        calls++;
      },
    );
    expect(find.text('Sync Now'), findsOneWidget);
    expect(_button(tester).onPressed, isNotNull);
    await tester.tap(_syncButton);
    await tester.pump();
    expect(calls, 1);
  });

  testWidgets('retry countdown decreases and disables manual requests', (
    tester,
  ) async {
    var remaining = const Duration(seconds: 5);
    var calls = 0;
    await _mount(
      tester,
      remaining: () => remaining,
      onSync: () async {
        calls++;
      },
    );
    expect(find.text('Retry in 5s'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    remaining = const Duration(seconds: 4);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Retry in 4s'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    remaining = Duration.zero;
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Sync Now'), findsOneWidget);
    expect(_button(tester).onPressed, isNotNull);
    expect(calls, 0); // The UI does not automatically sync.
  });

  testWidgets('fractional seconds round up; quota delay formats minutes', (
    tester,
  ) async {
    var remaining = const Duration(milliseconds: 1);
    await _mount(tester, remaining: () => remaining, onSync: () async {});
    expect(find.text('Retry in 1s'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    remaining = const Duration(minutes: 14, seconds: 59);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Retry in 14m 59s'), findsOneWidget);
    remaining = const Duration(hours: 1);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Retry in 1h 0m 0s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'blocked state shows manual cooldown rather than promising retry',
    (tester) async {
      await _mount(
        tester,
        remaining: () => const Duration(seconds: 5),
        onSync: () async {},
        automaticRetry: false,
      );
      expect(
        find.text('Manual sync available when the cooldown ends.'),
        findsOneWidget,
      );
      expect(
        find.text('Automatic retry when the cooldown ends.'),
        findsNothing,
      );
      expect(_button(tester).onPressed, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('syncing takes precedence and new cooldown updates label', (
    tester,
  ) async {
    var remaining = const Duration(seconds: 5);
    Future<void> onSync() async {}
    await _mount(tester, remaining: () => remaining, onSync: onSync);
    await _mount(
      tester,
      remaining: () => remaining,
      onSync: onSync,
      busy: true,
    );
    expect(find.text('Synchronizing...'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    remaining = const Duration(seconds: 10);
    await _mount(tester, remaining: () => remaining, onSync: onSync);
    expect(find.text('Retry in 10s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual request cannot bypass newly imposed deadline', (
    tester,
  ) async {
    var remaining = Duration.zero;
    var calls = 0;
    await _mount(
      tester,
      remaining: () => remaining,
      onSync: () async {
        calls++;
      },
    );
    remaining = const Duration(seconds: 5);
    await tester.tap(_syncButton);
    await tester.pump();
    expect(calls, 0);
    expect(find.text('Retry in 5s'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('manual operation disables duplicate submissions immediately', (
    tester,
  ) async {
    final pending = Completer<void>();
    var calls = 0;
    await _mount(
      tester,
      remaining: () => Duration.zero,
      onSync: () {
        calls++;
        return pending.future;
      },
    );
    await tester.tap(_syncButton);
    await tester.pump();
    expect(find.text('Synchronizing...'), findsOneWidget);
    expect(_button(tester).onPressed, isNull);
    expect(calls, 1);
    pending.complete();
    await tester.pump();
    expect(find.text('Sync Now'), findsOneWidget);
  });

  testWidgets(
    'resume recalculates deadline and disposal cancels display timer',
    (tester) async {
      var remaining = const Duration(seconds: 10);
      try {
        await _mount(tester, remaining: () => remaining, onSync: () async {});
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        remaining = const Duration(seconds: 2);
        await tester.pump(const Duration(seconds: 8));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pump();
        expect(find.text('Retry in 2s'), findsOneWidget);
      } finally {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
      await tester.pump(const Duration(minutes: 1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'existing scheduler owns retry; countdown never starts extra sync',
    (tester) async {
      var calls = 0;
      var remaining = const Duration(seconds: 5);
      final scheduler = TaskAutoSyncScheduler(
        runSync: () async {
          calls++;
          return calls == 1
              ? const TaskAutoSyncOutcome.retry(Duration(seconds: 5))
              : const TaskAutoSyncOutcome.idle();
        },
      );
      try {
        scheduler.resume();
        await tester.pump(Duration.zero);
        expect(calls, 1);
        await _mount(
          tester,
          remaining: () => remaining,
          onSync: scheduler.syncNow,
        );
        remaining = const Duration(seconds: 1);
        await tester.pump(const Duration(seconds: 4));
        expect(calls, 1);
        expect(_button(tester).onPressed, isNull);
        remaining = Duration.zero;
        await tester.pump(const Duration(seconds: 1));
        expect(calls, 2);
        expect(find.text('Sync Now'), findsOneWidget);
        await tester.pump(const Duration(seconds: 10));
        expect(calls, 2);
      } finally {
        scheduler.dispose();
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
