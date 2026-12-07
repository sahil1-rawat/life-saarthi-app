import 'dart:async';

enum TaskAutoSyncAction { idle, moreWork, retry, blocked }

class TaskAutoSyncOutcome {
  const TaskAutoSyncOutcome._(this.action, [this.retryDelay]);

  const TaskAutoSyncOutcome.idle() : this._(TaskAutoSyncAction.idle);

  const TaskAutoSyncOutcome.moreWork() : this._(TaskAutoSyncAction.moreWork);

  const TaskAutoSyncOutcome.retry(Duration delay)
    : this._(TaskAutoSyncAction.retry, delay);

  const TaskAutoSyncOutcome.blocked() : this._(TaskAutoSyncAction.blocked);

  final TaskAutoSyncAction action;
  final Duration? retryDelay;
}

class TaskAutoSyncScheduler {
  TaskAutoSyncScheduler({
    required Future<TaskAutoSyncOutcome> Function() runSync,
    Future<TaskAutoSyncOutcome> Function()? runManualSync,
  }) : _runSync = runSync,
       _runManualSync = runManualSync;

  static const Duration _debounceDelay = Duration(seconds: 3);

  static const Duration _nextBatchDelay = Duration(seconds: 1);

  static const Duration _minimumRetryDelay = Duration(seconds: 1);

  final Future<TaskAutoSyncOutcome> Function() _runSync;
  final Future<TaskAutoSyncOutcome> Function()? _runManualSync;

  Timer? _timer;

  Future<void>? _activeRun;

  bool _isForeground = false;
  bool _isDisposed = false;
  bool _isBlocked = false;

  bool _syncRequested = false;
  bool _retryScheduled = false;

  Object? _lastError;

  bool get isRunning => _activeRun != null;

  bool get isForeground => _isForeground;

  bool get isDisposed => _isDisposed;

  bool get isBlocked => _isBlocked;

  bool get hasScheduledSync => _timer?.isActive ?? false;

  Object? get lastError => _lastError;

  // =========================================
  // APP STARTUP / RESUME
  // =========================================

  void resume() {
    if (_isDisposed || _isForeground) {
      return;
    }

    _isForeground = true;

    if (_isBlocked) {
      return;
    }

    if (isRunning) {
      _syncRequested = true;
      return;
    }

    _schedule(Duration.zero);
  }

  // =========================================
  // APP BACKGROUND
  // =========================================

  void pause() {
    if (_isDisposed) {
      return;
    }

    _isForeground = false;

    _cancelTimer();
  }

  // =========================================
  // LOCAL TASK CHANGES
  // =========================================

  void requestSync() {
    if (_isDisposed || !_isForeground || _isBlocked) {
      return;
    }

    if (isRunning) {
      _syncRequested = true;
      return;
    }

    // Preserve the existing automatic retry delay.
    if (_retryScheduled) {
      return;
    }

    _schedule(_debounceDelay);
  }

  // =========================================
  // MANUAL SYNCHRONIZATION
  // =========================================

  Future<void> syncNow() {
    if (_isDisposed || !_isForeground) {
      return Future<void>.value();
    }

    // Join an existing manual or automatic sync.
    final activeRun = _activeRun;

    if (activeRun != null) {
      return activeRun;
    }

    // An explicit manual request may attempt
    // recovery from a previously blocked state.
    clearBlock();

    // Cancel redundant scheduled synchronization.
    _cancelTimer();

    // The engine still enforces its own retry backoff.
    return _startSync(manual: true);
  }

  // =========================================
  // SCHEDULE SYNCHRONIZATION
  // =========================================

  void _schedule(Duration delay, {bool isRetry = false}) {
    if (_isDisposed || !_isForeground || _isBlocked) {
      return;
    }

    _cancelTimer();

    _retryScheduled = isRetry;

    _timer = Timer(delay, () {
      _timer = null;
      _retryScheduled = false;

      unawaited(_startSync());
    });
  }

  // =========================================
  // SHARED SYNCHRONIZATION FUTURE
  // =========================================

  Future<void> _startSync({bool manual = false}) {
    if (_isDisposed || !_isForeground || _isBlocked) {
      return Future<void>.value();
    }

    final activeRun = _activeRun;

    if (activeRun != null) {
      return activeRun;
    }

    _syncRequested = false;

    final completion = Completer<void>();

    // Register the shared future before execution.
    _activeRun = completion.future;

    unawaited(_executeSync(completion, manual));

    return completion.future;
  }

  // =========================================
  // EXECUTE SYNCHRONIZATION
  // =========================================

  Future<void> _executeSync(Completer<void> completion, bool manual) async {
    try {
      final callback = manual ? (_runManualSync ?? _runSync) : _runSync;
      final outcome = await callback();

      if (_isDisposed) {
        return;
      }

      _lastError = null;

      if (outcome.action == TaskAutoSyncAction.blocked) {
        _isBlocked = true;
        _syncRequested = false;

        return;
      }

      if (!_isForeground) {
        return;
      }

      switch (outcome.action) {
        case TaskAutoSyncAction.idle:
          if (_syncRequested) {
            _schedule(_debounceDelay);
          }

          return;

        case TaskAutoSyncAction.moreWork:
          _schedule(_nextBatchDelay);

          return;

        case TaskAutoSyncAction.retry:
          final requestedDelay = outcome.retryDelay ?? _minimumRetryDelay;

          final delay = requestedDelay < _minimumRetryDelay
              ? _minimumRetryDelay
              : requestedDelay;

          _schedule(delay, isRetry: true);

          return;

        case TaskAutoSyncAction.blocked:
          return;
      }
    } catch (error) {
      if (!_isDisposed) {
        _lastError = error;
        _isBlocked = true;
        _syncRequested = false;
      }
    } finally {
      // Release the active run before notifying callers.
      _activeRun = null;

      completion.complete();
    }
  }

  // =========================================
  // RECOVER FROM BLOCKED STATE
  // =========================================

  void clearBlock() {
    if (_isDisposed) {
      return;
    }

    _isBlocked = false;
    _lastError = null;
  }

  // =========================================
  // CANCEL TIMER
  // =========================================

  void _cancelTimer() {
    _timer?.cancel();

    _timer = null;
    _retryScheduled = false;
  }

  // =========================================
  // WAIT FOR ACTIVE SYNCHRONIZATION
  // =========================================

  Future<void> waitForIdle() {
    return _activeRun ?? Future<void>.value();
  }

  // =========================================
  // DISPOSE SCHEDULER
  // =========================================

  void dispose() {
    if (_isDisposed) {
      return;
    }

    _isDisposed = true;
    _isForeground = false;
    _syncRequested = false;

    _cancelTimer();
  }
}
