import 'package:life_saarthi_app/core/utils/app_logger_utils.dart';

import 'time_api_service.dart';
import 'time_service.dart';

class TimeInitializer {
  TimeInitializer._();

  static final TimeInitializer instance = TimeInitializer._();

  final TimeApiService _timeApiService = TimeApiService();

  Future<void>? _inFlight;

  // Prevent overlapping synchronization attempts.
  Future<void> initialize() {
    return _inFlight ??= _synchronize().whenComplete(() {
      _inFlight = null;
    });
  }

  Future<void> _synchronize() async {
    final timeService = TimeService.instance;

    // Priority 1: Our Time API.
    try {
      final serverTime = await _timeApiService.getServerTime();

      timeService.synchronize(serverTime, source: TimeSource.primaryApi);

      AppLogger.log('TIME SYNC SUCCESS: Primary API', level: LogLevel.success);

      return;
    } catch (e) {
      AppLogger.log('PRIMARY TIME API FAILED: $e', level: LogLevel.error);
    }

    // Priority 2: Google NTP.
    try {
      final googleTime = await _timeApiService.getGoogleTime();

      timeService.synchronize(googleTime, source: TimeSource.googleNtp);

      AppLogger.log('TIME SYNC SUCCESS: Google NTP');

      return;
    } catch (e) {
      AppLogger.log('GOOGLE NTP FAILED: $e');
    }

    // Priority 3: Keep existing synchronized clock
    // or use the device clock automatically.
    if (timeService.isSynchronized) {
      AppLogger.log('TIME FALLBACK: Using last synchronized clock');
    } else {
      AppLogger.log('TIME FALLBACK: Using device clock');
    }
  }
}
