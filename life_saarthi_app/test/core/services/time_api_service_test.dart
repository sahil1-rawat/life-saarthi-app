import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:life_saarthi_app/core/constants/api_constants.dart';
import 'package:life_saarthi_app/core/services/time_api_service.dart';

void main() {
  testWidgets('an unanswered time request times out at the client boundary', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final client = MockClient((_) => pending.future);
    addTearDown(client.close);
    final service = TimeApiService(client: client);
    final result = expectLater(
      service.getServerTime(),
      throwsA(isA<TimeoutException>()),
    );
    await tester.pump(const Duration(seconds: 3));
    await result;
    pending.complete(
      http.Response('{"server_time":"2026-12-12T10:00:00Z"}', 200),
    );
    await tester.pump();
  });

  TimeApiService serviceWithResponse(String body, int status) {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url, Uri.parse(ApiConstants.serverTime));
      return http.Response(body, status);
    });
    addTearDown(client.close);
    return TimeApiService(client: client);
  }

  test('normalizes an explicit server timezone offset to UTC', () async {
    final service = serviceWithResponse(
      '{"server_time":"2026-12-12T15:30:00+05:30"}',
      200,
    );
    final time = await service.getServerTime();
    expect(time, DateTime.utc(2026, 12, 12, 10));
    expect(time.isUtc, isTrue);
  });

  test('rejects ambiguous server time without a timezone', () async {
    final service = serviceWithResponse(
      '{"server_time":"2026-12-12T15:30:00"}',
      200,
    );
    await expectLater(service.getServerTime(), throwsFormatException);
  });

  test(
    'rejects a non-string timestamp even when HTTP reports success',
    () async {
      final service = serviceWithResponse('{"server_time":0}', 200);
      await expectLater(service.getServerTime(), throwsFormatException);
    },
  );

  test(
    'rejects an unavailable endpoint even when its body contains a timestamp',
    () async {
      final service = serviceWithResponse(
        '{"server_time":"2026-12-12T10:00:00Z"}',
        503,
      );
      await expectLater(service.getServerTime(), throwsA(isA<Exception>()));
    },
  );
}
