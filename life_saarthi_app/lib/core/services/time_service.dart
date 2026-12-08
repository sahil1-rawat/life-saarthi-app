import 'dart:async';

import 'package:flutter/foundation.dart';

enum TimeSource { primaryApi, googleNtp, device }

class TimeService extends ChangeNotifier {
  TimeService._();

  static final TimeService instance = TimeService._();

  DateTime? _serverTimeAtSync;
  Stopwatch? _stopwatch;

  Timer? _ticker;

  TimeSource _source = TimeSource.device;

  DateTime? _lastSyncTime;

  TimeSource get source => _source;

  bool get isSynchronized => _serverTimeAtSync != null;

  DateTime? get lastSyncTime => _lastSyncTime;

  DateTime get nowUtc {
    if (_serverTimeAtSync == null || _stopwatch == null) {
      return DateTime.now().toUtc();
    }

    return _serverTimeAtSync!.add(_stopwatch!.elapsed);
  }

  DateTime get now => nowUtc.toLocal();

  DateTime get today {
    final current = now;

    return DateTime(current.year, current.month, current.day);
  }

  // Start UI clock updates even when completely offline.
  void start() {
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      notifyListeners();
    });
  }

  void synchronize(
    DateTime serverTimeUtc, {
    TimeSource source = TimeSource.primaryApi,
  }) {
    _serverTimeAtSync = serverTimeUtc.toUtc();

    _stopwatch?.stop();
    _stopwatch = Stopwatch()..start();

    _source = source;
    _lastSyncTime = now;

    start();

    notifyListeners();
  }

  bool isToday(DateTime date) {
    final current = today;
    final localDate = date.toLocal();

    return localDate.year == current.year &&
        localDate.month == current.month &&
        localDate.day == current.day;
  }

  bool isYesterday(DateTime date) {
    final current = today;

    final yesterday = DateTime(current.year, current.month, current.day - 1);

    final localDate = date.toLocal();

    return localDate.year == yesterday.year &&
        localDate.month == yesterday.month &&
        localDate.day == yesterday.day;
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _stopwatch?.stop();

    super.dispose();
  }
}
