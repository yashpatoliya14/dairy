import 'dart:convert';
import 'dart:io';

import 'package:dairy/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('queued entry survives a network failure and is retried with the same requestId', () async {
    SharedPreferences.setMockInitialValues({
      'dairy_jwt': 'token',
      'dairy_jwt_expiry': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
    });
    final bodies = <Map<String, dynamic>>[];
    var online = false;
    final api = ApiService(
      baseUrl: 'https://api.test',
      client: MockClient((req) async {
        if (req.method != 'POST') return http.Response('[]', 200);
        bodies.add(Map<String, dynamic>.from(jsonDecode(req.body) as Map));
        if (!online) throw const SocketException('offline');
        return http.Response('{"id":"e1"}', 201);
      }),
    );
    await api.loadSession();

    await api.queueMilkEntry('c1', date: DateTime(2026, 11, 5), liters: 2, price: 60, mode: 'replace');
    await api.flushOutbox();
    expect(api.pendingEntries.value, 1, reason: 'kept after a failed send');
    final stored = (await SharedPreferences.getInstance()).getString('dairy_entry_outbox')!;
    expect(jsonDecode(stored), hasLength(1), reason: 'stored on the phone, survives an app kill');

    online = true;
    await api.flushOutbox();
    expect(api.pendingEntries.value, 0);
    expect(bodies, hasLength(2));
    expect(bodies[0]['requestId'], bodies[1]['requestId']);
    expect(bodies[1], containsPair('entryDate', '2026-11-05'));
    expect(bodies[1], isNot(contains('customerId')));
  });

  test('an entry the server refuses for good is dropped and reported', () async {
    SharedPreferences.setMockInitialValues({
      'dairy_jwt': 'token',
      'dairy_jwt_expiry': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
    });
    final api = ApiService(
      baseUrl: 'https://api.test',
      client: MockClient((req) async => req.method == 'POST'
          ? http.Response('{"message":"Customer not found"}', 404)
          : http.Response('[]', 200)),
    );
    await api.loadSession();
    await api.queueMilkEntry('gone', date: DateTime(2026, 11, 5), liters: 1, price: 60);
    await api.flushOutbox();
    expect(api.pendingEntries.value, 0);
    expect(api.rejectedEntry.value, contains('2026-11-05'));
  });
}
