import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:life_saarthi_app/core/utils/app_logger_utils.dart';

import 'time_initializer.dart';
import 'time_service.dart';

class AppLifecycleService with WidgetsBindingObserver {
  AppLifecycleService._();

  static final AppLifecycleService instance = AppLifecycleService._();

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;

  Timer? _retryTimer;

  bool _initialized = false;
  bool _active = true;
  bool _isSyncing = false;
  bool _retryRequested = false;

  static const Duration _retryInterval = Duration(minutes: 1);

  static const Duration _refreshInterval = Duration(minutes: 30);

  void initialize() {
    if (_initialized) return;

    _initialized = true;
    _active = true;

    WidgetsBinding.instance.addObserver(this);

    TimeService.instance.start();

    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      (results) {
        final hasConnection = results.any(
          (result) => result != ConnectivityResult.none,
        );

        if (hasConnection && _active) {
          unawaited(_synchronizeTime());
        }
      },
      onError: (Object error) {
        AppLogger.log('CONNECTIVITY LISTENER ERROR: $error');
      },
    );

    // Non-blocking initial synchronization.
    unawaited(_synchronizeTime());
  }

  Future<void> _synchronizeTime() async {
    if (!_initialized || !_active) return;

    if (_isSyncing) {
      _retryRequested = true;
      return;
    }

    _retryTimer?.cancel();
    _isSyncing = true;

    try {
      await TimeInitializer.instance.initialize();
    } finally {
      _isSyncing = false;

      if (_initialized && _active) {
        final Duration delay;

        if (_retryRequested) {
          delay = const Duration(seconds: 1);
        } else if (TimeService.instance.source == TimeSource.primaryApi) {
          delay = _refreshInterval;
        } else {
          delay = _retryInterval;
        }

        _retryRequested = false;

        _retryTimer = Timer(delay, () {
          unawaited(_synchronizeTime());
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _active = true;

      unawaited(_synchronizeTime());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _active = false;

      _retryTimer?.cancel();
    }
  }

  void dispose() {
    if (!_initialized) return;

    _initialized = false;
    _active = false;
    _retryRequested = false;

    _retryTimer?.cancel();
    _retryTimer = null;

    final subscription = _connectivitySubscription;
    _connectivitySubscription = null;

    if (subscription != null) {
      unawaited(subscription.cancel());
    }

    WidgetsBinding.instance.removeObserver(this);
  }
}
