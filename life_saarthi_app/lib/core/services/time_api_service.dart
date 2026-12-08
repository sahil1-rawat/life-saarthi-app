import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:life_saarthi_app/core/utils/app_logger_utils.dart';
import 'package:ntp/ntp.dart';

import '../constants/api_constants.dart';

class TimeApiService {
  TimeApiService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 3);

  // Primary time source.
  Future<DateTime> getServerTime() async {
    final response = await _client
        .get(Uri.parse(ApiConstants.serverTime))
        .timeout(_timeout);

    if (response.statusCode != 200) {
      throw Exception(
        'Failed to fetch server time. '
        'Status code: ${response.statusCode}',
      );
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;

    final serverTime = data['server_time'];

    if (serverTime is! String) {
      throw const FormatException('Invalid server time response.');
    }

    final parsedTime = DateTime.parse(serverTime);

    if (!parsedTime.isUtc) {
      throw const FormatException('Server time must include a timezone.');
    }

    AppLogger.log('Primary API time: $serverTime');

    return parsedTime.toUtc();
  }

  // Secondary time source.
  Future<DateTime> getGoogleTime() async {
    final offset = await NTP
        .getNtpOffset(lookUpAddress: 'time.google.com', timeout: _timeout)
        .timeout(_timeout);

    final googleTime = DateTime.now().toUtc().add(
      Duration(milliseconds: offset),
    );

    AppLogger.log('Google NTP time: $googleTime');

    return googleTime;
  }
}
