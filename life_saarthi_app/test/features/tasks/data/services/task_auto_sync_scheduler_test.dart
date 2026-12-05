import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:life_saarthi_app/features/tasks/data/services/task_auto_sync_scheduler.dart';

// =========================================
// FAKE SYNCHRONIZATION CALLBACK
// =========================================

class SyncHarness {
  int calls = 0;

  Future<TaskAutoSyncOutcome> Function(int callNumber)? onCall;

  Future<TaskAutoSyncOutcome> runSync() async {
    calls++;

    final callback = onCall;

    if (callback != null) {
      return callback(calls);
    }

    return const TaskAutoSyncOutcome.idle();
  }
}

// =========================================
// REUSABLE TEST SETUP
// =========================================

void schedulerTest(
  String description,
  Future<void> Function(
    WidgetTester tester,
    TaskAutoSyncScheduler scheduler,
    SyncHarness harness,
  )
  body,
) {
  testWidgets(description, (tester) async {
    final harness = SyncHarness();

    final scheduler = TaskAutoSyncScheduler(runSync: harness.runSync);

    try {
      await body(tester, scheduler, harness);
    } finally {
      // Every test must release its timers.
      scheduler.dispose();

      await tester.pump();
    }
  });
}

void main() {
  group('TaskAutoSyncScheduler', () {
    // =====================================
    // STARTUP AND RESUME
    // =====================================

    schedulerTest('01: Scheduler initially inactive', (
      tester,
      scheduler,
      harness,
    ) async {
      expect(scheduler.isForeground, isFalse);
      expect(scheduler.isRunning, isFalse);
      expect(scheduler.isDisposed, isFalse);
      expect(scheduler.isBlocked, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 0);
    });

    schedulerTest('02: Resume triggers initial sync', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      expect(scheduler.isForeground, isTrue);
      expect(scheduler.hasScheduledSync, isTrue);

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);
      expect(scheduler.isRunning, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);
    });

    schedulerTest('03: Repeated resume avoids duplicate sync', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();
      scheduler.resume();
      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      scheduler.resume();

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 1);
    });

    // =====================================
    // DEBOUNCE
    // =====================================

    schedulerTest('04: Local change respects debounce', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      scheduler.requestSync();

      await tester.pump(const Duration(milliseconds: 2999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);
    });

    schedulerTest('05: Multiple local changes combine into one sync', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 1));

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 1));

      scheduler.requestSync();

      await tester.pump(const Duration(milliseconds: 2999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 2);
    });

    // =====================================
    // CONCURRENT REQUESTS
    // =====================================

    schedulerTest('06: Concurrent synchronization prevented', (
      tester,
      scheduler,
      harness,
    ) async {
      final operation = Completer<TaskAutoSyncOutcome>();

      harness.onCall = (callNumber) {
        if (callNumber == 1) {
          return operation.future;
        }

        return Future.value(const TaskAutoSyncOutcome.idle());
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isRunning, isTrue);
      expect(harness.calls, 1);

      scheduler.requestSync();
      scheduler.requestSync();
      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 1);
      expect(scheduler.isRunning, isTrue);

      operation.complete(const TaskAutoSyncOutcome.idle());

      await tester.pump();

      expect(scheduler.isRunning, isFalse);
    });

    schedulerTest('07: Changes during sync trigger follow-up', (
      tester,
      scheduler,
      harness,
    ) async {
      final operation = Completer<TaskAutoSyncOutcome>();

      harness.onCall = (callNumber) {
        if (callNumber == 1) {
          return operation.future;
        }

        return Future.value(const TaskAutoSyncOutcome.idle());
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      scheduler.requestSync();
      scheduler.requestSync();

      operation.complete(const TaskAutoSyncOutcome.idle());

      await tester.pump();

      expect(scheduler.hasScheduledSync, isTrue);

      await tester.pump(const Duration(milliseconds: 2999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);
      expect(scheduler.hasScheduledSync, isFalse);
    });

    // =====================================
    // BATCH PROCESSING
    // =====================================

    schedulerTest('08: Additional batch processed automatically', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.moreWork();
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);
      expect(scheduler.hasScheduledSync, isFalse);
    });

    // =====================================
    // RETRY BACKOFF
    // =====================================

    schedulerTest('09: Retry delay respected', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.retry(Duration(seconds: 5));
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);
      expect(scheduler.hasScheduledSync, isTrue);

      await tester.pump(const Duration(milliseconds: 4999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);
      expect(scheduler.hasScheduledSync, isFalse);
    });

    schedulerTest('10: Local changes cannot bypass retry delay', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.retry(Duration(seconds: 10));
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      await tester.pump(const Duration(seconds: 1));

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 3));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 5999));

      expect(harness.calls, 1);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 2);
    });

    // =====================================
    // BLOCKED STATE
    // =====================================

    schedulerTest('11: Blocked outcome prevents automatic sync', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.blocked();
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isBlocked, isTrue);

      scheduler.requestSync();

      scheduler.pause();
      scheduler.resume();

      await tester.pump(const Duration(minutes: 1));

      expect(harness.calls, 1);
      expect(scheduler.hasScheduledSync, isFalse);

      scheduler.clearBlock();

      expect(scheduler.isBlocked, isFalse);

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 3));

      expect(harness.calls, 2);
    });

    schedulerTest('12: Unexpected exception blocks scheduler', (
      tester,
      scheduler,
      harness,
    ) async {
      final error = StateError('Unexpected synchronization failure');

      harness.onCall = (callNumber) async {
        throw error;
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isBlocked, isTrue);
      expect(scheduler.isRunning, isFalse);
      expect(scheduler.lastError, same(error));
      expect(scheduler.hasScheduledSync, isFalse);

      scheduler.requestSync();

      await tester.pump(const Duration(minutes: 2));

      expect(harness.calls, 1);
    });

    // =====================================
    // APPLICATION LIFECYCLE
    // =====================================

    schedulerTest('13: Background pause cancels scheduled sync', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      await tester.pump(Duration.zero);

      scheduler.requestSync();

      expect(scheduler.hasScheduledSync, isTrue);

      scheduler.pause();

      expect(scheduler.isForeground, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      scheduler.requestSync();

      await tester.pump(const Duration(minutes: 1));

      expect(harness.calls, 1);

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 2);
    });

    // =====================================
    // SESSION DISPOSAL
    // =====================================

    schedulerTest('14: Disposal cancels pending sync', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      await tester.pump(Duration.zero);

      scheduler.requestSync();

      expect(scheduler.hasScheduledSync, isTrue);

      scheduler.dispose();

      expect(scheduler.isDisposed, isTrue);
      expect(scheduler.isForeground, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      scheduler.resume();
      scheduler.requestSync();
      scheduler.clearBlock();

      await tester.pump(const Duration(minutes: 1));

      expect(harness.calls, 1);
    });

    schedulerTest('15: Disposal during active sync prevents follow-up', (
      tester,
      scheduler,
      harness,
    ) async {
      final operation = Completer<TaskAutoSyncOutcome>();

      harness.onCall = (callNumber) {
        return operation.future;
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isRunning, isTrue);

      scheduler.requestSync();

      scheduler.dispose();

      operation.complete(const TaskAutoSyncOutcome.moreWork());

      await tester.pump();

      expect(scheduler.isDisposed, isTrue);
      expect(scheduler.isRunning, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      await tester.pump(const Duration(minutes: 1));

      expect(harness.calls, 1);
    });

    // =====================================
    // MANUAL SYNCHRONIZATION COORDINATION
    // =====================================

    schedulerTest('16: Manual sync cancels pending debounce', (
      tester,
      scheduler,
      harness,
    ) async {
      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      scheduler.requestSync();

      expect(scheduler.hasScheduledSync, isTrue);

      await tester.pump(const Duration(seconds: 1));

      await scheduler.syncNow();

      expect(harness.calls, 2);
      expect(scheduler.hasScheduledSync, isFalse);

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 2);
    });

    schedulerTest('17: Manual requests join active automatic sync', (
      tester,
      scheduler,
      harness,
    ) async {
      final operation = Completer<TaskAutoSyncOutcome>();

      harness.onCall = (_) => operation.future;

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);
      expect(scheduler.isRunning, isTrue);

      final first = scheduler.syncNow();
      final second = scheduler.syncNow();

      expect(first, same(second));
      expect(first, same(scheduler.waitForIdle()));

      expect(harness.calls, 1);

      operation.complete(const TaskAutoSyncOutcome.idle());

      await first;
      await second;

      expect(scheduler.isRunning, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 1);
    });

    schedulerTest('18: Manual sync recovers blocked scheduler', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.blocked();
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isBlocked, isTrue);
      expect(harness.calls, 1);

      await scheduler.syncNow();

      expect(scheduler.isBlocked, isFalse);
      expect(harness.calls, 2);

      scheduler.requestSync();

      await tester.pump(const Duration(seconds: 3));

      expect(harness.calls, 3);
    });

    schedulerTest('19: Manual sync schedules returned retry delay', (
      tester,
      scheduler,
      harness,
    ) async {
      harness.onCall = (callNumber) async {
        if (callNumber == 1) {
          return const TaskAutoSyncOutcome.retry(Duration(seconds: 10));
        }

        if (callNumber == 2) {
          return const TaskAutoSyncOutcome.retry(Duration(seconds: 5));
        }

        return const TaskAutoSyncOutcome.idle();
      };

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(harness.calls, 1);

      await scheduler.syncNow();

      expect(harness.calls, 2);
      expect(scheduler.hasScheduledSync, isTrue);

      await tester.pump(const Duration(milliseconds: 4999));

      expect(harness.calls, 2);

      await tester.pump(const Duration(milliseconds: 1));

      expect(harness.calls, 3);
      expect(scheduler.hasScheduledSync, isFalse);

      // The original retry timer must not fire.
      await tester.pump(const Duration(seconds: 10));

      expect(harness.calls, 3);
    });

    schedulerTest('20: Shutdown waits for active sync safely', (
      tester,
      scheduler,
      harness,
    ) async {
      final operation = Completer<TaskAutoSyncOutcome>();

      harness.onCall = (_) => operation.future;

      scheduler.resume();

      await tester.pump(Duration.zero);

      expect(scheduler.isRunning, isTrue);

      scheduler.dispose();

      bool idleReached = false;

      final shutdownWait = scheduler.waitForIdle().then((_) {
        idleReached = true;
      });

      await tester.pump();

      expect(idleReached, isFalse);

      // A disposed scheduler rejects new requests.
      await scheduler.syncNow();

      expect(harness.calls, 1);

      operation.complete(const TaskAutoSyncOutcome.moreWork());

      await shutdownWait;

      expect(idleReached, isTrue);
      expect(scheduler.isRunning, isFalse);
      expect(scheduler.hasScheduledSync, isFalse);

      await tester.pump(const Duration(minutes: 1));

      expect(harness.calls, 1);
    });
  });
}
