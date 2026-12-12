import 'dart:convert';
import 'dart:typed_data';

import 'package:dairy/core/api/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake server: one payment QR per account, keyed by the login token.
MockClient server(Map<String, String?> qrByToken, {bool offline = false}) => MockClient((req) async {
      if (req.url.path == '/auth/login') {
        final email = (jsonDecode(req.body) as Map)['email'] as String;
        return http.Response(jsonEncode({'token': 'token-$email'}), 200);
      }
      if (offline) throw http.ClientException('no internet');
      final token = req.headers['Authorization']!.replaceFirst('Bearer ', '');
      if (req.url.path == '/settings/payment-qr' && req.method == 'GET') {
        return http.Response(jsonEncode({'image': qrByToken[token]}), 200);
      }
      if (req.url.path == '/settings/payment-qr' && req.method == 'PUT') {
        qrByToken[token] = (jsonDecode(req.body) as Map)['image'] as String?;
        return http.Response(jsonEncode({'image': qrByToken[token]}), 200);
      }
      return http.Response('{}', 404);
    });

void main() {
  final qrA = Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]);

  setUp(() => SharedPreferences.setMockInitialValues({
        // A QR saved by an older app version, on the phone only (belongs to nobody in particular).
        'payment_qr_b64': base64Encode([9, 9, 9]),
      }));

  test('payment QR belongs to the account: sign out and in as another account shows none', () async {
    final qrs = <String, String?>{};
    final api = ApiService(baseUrl: 'https://example.test', client: server(qrs));

    await api.login('a@test', 'pw');
    expect(await api.getPaymentQr(), isNull); // the old phone-only QR is not shown to anyone
    await api.setPaymentQr(qrA);
    expect(await api.getPaymentQr(), qrA);
    expect(qrs['token-a@test'], base64Encode(qrA)); // saved on the server

    await api.logout();
    await api.login('b@test', 'pw');
    expect(await api.getPaymentQr(), isNull); // B never sees A's QR

    await api.logout();
    await api.login('a@test', 'pw');
    expect(await api.getPaymentQr(), qrA); // A gets it back, from the server

    await api.setPaymentQr(null);
    expect(await api.getPaymentQr(), isNull);
    expect(qrs['token-a@test'], isNull);
  });

  test('offline, the signed-in account still has its own saved copy, and nothing after sign-out', () async {
    final qrs = <String, String?>{'token-a@test': base64Encode(qrA)};
    final online = ApiService(baseUrl: 'https://example.test', client: server(qrs));
    await online.login('a@test', 'pw');
    expect(await online.getPaymentQr(), qrA);
    await Future<void>.delayed(Duration.zero); // disk copy written

    // App restarted without internet: same account, copy from the phone.
    final offline = ApiService(baseUrl: 'https://example.test', client: server(qrs, offline: true));
    await offline.loadSession();
    expect(await offline.getPaymentQr(), qrA);

    await offline.logout();
    expect((await SharedPreferences.getInstance()).getString('payment_qr_cache'), isNull);
    expect((await SharedPreferences.getInstance()).getString('payment_qr_b64'), isNull);
  });
}
