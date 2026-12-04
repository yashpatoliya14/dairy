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

  test('entries queued by one account are never sent with, or shown to, another account', () async {
    SharedPreferences.setMockInitialValues({});
    final sent = <String>[]; // "token-subject customer"
    var online = false;
    var loginAs = 'user-b';
    final api = ApiService(
      baseUrl: 'https://api.test',
      client: MockClient((req) async {
        if (req.url.path.startsWith('/auth/')) return http.Response(jsonEncode({'token': _jwt(loginAs)}), 200);
        if (req.method != 'POST') return http.Response('[]', 200);
        if (!online) throw const SocketException('offline');
        final sub = ApiService.extractJwtSubject(req.headers['authorization']!.substring(7));
        sent.add('$sub ${req.url.pathSegments[1]}');
        return http.Response('{"id":"e"}', 201);
      }),
    );
    (await SharedPreferences.getInstance()).setString('dairy_jwt', _jwt('user-a'));
    await api.loadSession();
    expect(api.accountId, 'user-a');

    // A saves offline, then signs out; B signs in on the same phone.
    await api.queueMilkEntry('a-customer', date: DateTime(2026, 12, 4), liters: 1, price: 60);
    expect(api.pendingEntries.value, 1);
    await api.logout();
    online = true;
    await api.login('b@test.com', 'secret12');
    expect(api.accountId, 'user-b');
    await api.flushOutbox();
    expect(sent, isEmpty, reason: "A's entry must not go out with B's login");
    expect(api.pendingEntries.value, 0, reason: "B does not see A's pending count");
    expect(api.queuedEntries(), isEmpty);

    // B's own entries still go out.
    await api.queueMilkEntry('b-customer', date: DateTime(2026, 12, 4), liters: 2, price: 60);
    await api.flushOutbox();
    expect(sent, ['user-b b-customer']);

    // A comes back: A's entry is delivered with A's login.
    await api.logout();
    loginAs = 'user-a';
    await api.login('a@test.com', 'secret12');
    await api.flushOutbox();
    expect(sent, ['user-b b-customer', 'user-a a-customer']);
    expect(api.pendingEntries.value, 0);
  });
}

String _jwt(String sub) {
  String part(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  final exp = DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256'})}.${part({'sub': sub, 'exp': exp})}.sig';
}
