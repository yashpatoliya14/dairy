import 'dart:convert';

import 'package:dairy/core/api/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('prefetch caches every customer month; a change drops that customer', () async {
    final now = DateTime.now();
    SharedPreferences.setMockInitialValues({
      'dairy_jwt': 'token',
      'dairy_jwt_expiry': now.add(const Duration(days: 1)).millisecondsSinceEpoch,
    });
    final calls = <String>[];
    final api = ApiService(
      baseUrl: 'https://api.test',
      client: MockClient((req) async {
        calls.add('${req.method} ${req.url.path}?${req.url.query}');
        if (req.url.path == '/customers/monthly-bills') {
          return http.Response(jsonEncode([
            for (final cid in ['c1', 'c2'])
              {
                'customerId': cid,
                'thisMonthBill': 120,
                'monthEntries': {'daysInMonth': 30, 'entriesCount': 1, 'totalLiters': 2, 'totalAmount': 120, 'entries': []},
              },
          ]), 200);
        }
        return http.Response('{}', 200);
      }),
    );
    await api.loadSession();

    await api.prefetchMonthBundle();
    expect(calls.single, contains('entries=1'));
    final c1 = api.cachedMonth('c1', now.year, now.month)!;
    expect(c1['month']['totalAmount'], 120);
    expect(c1['summary']['thisMonthBill'], 120);
    expect(c1['summary'], isNot(contains('monthEntries')));

    // Saving an entry for c1 invalidates only c1.
    await api.addMilkEntry('c1', date: now, liters: 2, price: 60);
    expect(api.cachedMonth('c1', now.year, now.month), isNull);
    expect(api.cachedMonth('c2', now.year, now.month), isNotNull);
  });
}
