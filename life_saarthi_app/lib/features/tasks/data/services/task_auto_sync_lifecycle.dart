import 'dart:async';

import 'package:flutter/widgets.dart';

import 'task_auto_sync_scheduler.dart';

class TaskAutoSyncLifecycle with WidgetsBindingObserver {
  TaskAutoSyncLifecycle({
    required TaskAutoSyncScheduler scheduler,
    required Stream<void> localChanges,
  }) : _scheduler = scheduler,
       _localChanges = localChanges;

  final TaskAutoSyncScheduler _scheduler;

  final Stream<void> _localChanges;

  StreamSubscription<void>? _localChangesSubscription;

  bool _isStarted = false;
  bool _isClosed = false;

  Future<void>? _closeFuture;

  bool get isStarted => _isStarted;

  bool get isClosed => _isClosed;

  // =========================================
  // START LIFECYCLE OBSERVATION
  // =========================================

  void start() {
    if (_isStarted || _isClosed) {
      return;
    }

    _isStarted = true;

    WidgetsBinding.instance.addObserver(this);

    // Subscribe to successful local task mutations.
    _localChangesSubscription = _localChanges.listen((_) {
      if (_isClosed) {
        return;
      }

      _scheduler.requestSync();
    });

    // Handle the application's current lifecycle state.
    final currentState = WidgetsBinding.instance.lifecycleState;

    if (currentState == AppLifecycleState.resumed) {
      _scheduler.resume();
    } else {
      _scheduler.pause();
    }
  }

  // =========================================
  // APPLICATION LIFECYCLE CHANGES
  // =========================================

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isStarted || _isClosed) {
      return;
    }

    switch (state) {
      case AppLifecycleState.resumed:
        _scheduler.resume();
        return;

      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _scheduler.pause();
        return;
    }
  }

  // =========================================
  // SESSION-SAFE CLEANUP
  // =========================================

  Future<void> close() {
    return _closeFuture ??= _close();
  }

  Future<void> _close() async {
    if (_isClosed) {
      return;
    }

    _isClosed = true;

    // Immediately prevent new scheduled operations.
    _scheduler.dispose();

    // Stop observing application lifecycle changes.
    if (_isStarted) {
      WidgetsBinding.instance.removeObserver(this);
    }

    _isStarted = false;

    // Stop receiving local mutation events.
    final subscription = _localChangesSubscription;

    _localChangesSubscription = null;

    await subscription?.cancel();
  }
}
