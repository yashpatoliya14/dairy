import 'dart:convert';

import 'package:dairy/core/api/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('messages list is cached per day and survives an app restart', () async {
    SharedPreferences.setMockInitialValues({
      'dairy_jwt': 'token',
      'dairy_jwt_expiry': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
    });
    final client = MockClient((_) async =>
        http.Response(jsonEncode({'date': '2026-12-03', 'customers': [{'customer': {'id': 'c1'}}]}), 200));

    final api = ApiService(baseUrl: 'https://example.test', client: client);
    await api.loadSession();
    expect(await api.cachedDailySummary('2026-12-03'), isNull);
    await api.getDailySummary(date: '2026-12-03');
    expect((await api.cachedDailySummary('2026-12-03'))!['customers'], hasLength(1));
    await Future<void>.delayed(Duration.zero); // let the disk write finish

    // A fresh ApiService (app restart) reads the same day from disk, but not another day.
    final restarted = ApiService(baseUrl: 'https://example.test', client: client);
    expect((await restarted.cachedDailySummary('2026-12-03'))!['date'], '2026-12-03');
    expect(await restarted.cachedDailySummary('2026-12-02'), isNull);

    // Signing out must not leave this account's message list for the next account.
    await restarted.logout();
    expect(await restarted.cachedDailySummary('2026-12-03'), isNull);
    expect(await ApiService(baseUrl: 'https://example.test', client: client).cachedDailySummary('2026-12-03'), isNull);
  });
}
