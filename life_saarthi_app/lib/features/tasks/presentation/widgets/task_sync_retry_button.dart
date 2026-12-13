import 'dart:async';

import 'package:flutter/material.dart';

/// Displays the engine's actual retry deadline. This widget never starts a
/// synchronization by itself; the session scheduler owns automatic retries.
class TaskSyncRetryButton extends StatefulWidget {
  const TaskSyncRetryButton({
    super.key,
    required this.isSyncing,
    required this.remainingRetryDelay,
    required this.onSync,
    this.automaticRetry = true,
  });

  final bool isSyncing;
  final bool automaticRetry;
  final Duration Function() remainingRetryDelay;
  final Future<void> Function() onSync;

  @override
  State<TaskSyncRetryButton> createState() => _TaskSyncRetryButtonState();
}

class _TaskSyncRetryButtonState extends State<TaskSyncRetryButton>
    with WidgetsBindingObserver {
  Timer? _timer;
  int _seconds = 0;
  bool _foreground = true;
  bool _visible = true;
  bool _manualStarting = false;

  int _readSeconds() {
    final remaining = widget.remainingRetryDelay().inMicroseconds;
    if (remaining <= 0) return 0;
    return (remaining + Duration.microsecondsPerSecond - 1) ~/
        Duration.microsecondsPerSecond;
  }

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _seconds = _readSeconds();
    _updateTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible) _seconds = _readSeconds();
    _updateTimer();
  }

  @override
  void didUpdateWidget(covariant TaskSyncRetryButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _seconds = _readSeconds();
    _updateTimer();
  }

  void _updateTimer() {
    if (!_foreground || !_visible || widget.isSyncing || _seconds == 0) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  void _refresh() {
    if (!mounted) return;
    final seconds = _readSeconds();
    if (seconds != _seconds) {
      setState(() => _seconds = seconds);
    }
    _updateTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _refresh();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> _sync() async {
    // Recheck the authoritative deadline even if a tap arrives just before
    // the next display tick or parent rebuild.
    if (widget.isSyncing || _manualStarting || !_foreground) return;
    if (_readSeconds() > 0) {
      _refresh();
      return;
    }
    setState(() => _manualStarting = true);
    try {
      await widget.onSync();
    } finally {
      if (mounted) {
        setState(() {
          _manualStarting = false;
          _seconds = _readSeconds();
        });
        _updateTimer();
      }
    }
  }

  String _formatRemaining(int seconds) {
    if (seconds < 60) return '${seconds}s';
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    final rest = seconds % 60;
    if (hours > 0) return '${hours}h ${minutes}m ${rest}s';
    return '${minutes}m ${rest}s';
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.isSyncing || _manualStarting;
    final waiting = _seconds > 0;
    final label = busy
        ? 'Synchronizing...'
        : waiting
        ? 'Retry in ${_formatRemaining(_seconds)}'
        : 'Sync Now';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!busy && waiting) ...[
          Text(
            widget.automaticRetry
                ? 'Automatic retry when the cooldown ends.'
                : 'Manual sync available when the cooldown ends.',
          ),
          const SizedBox(height: 8),
        ],
        FilledButton.icon(
          onPressed: busy || waiting ? null : _sync,
          icon: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(waiting ? Icons.schedule : Icons.sync),
          label: Text(label),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
