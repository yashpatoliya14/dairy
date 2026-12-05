import 'package:dairy/services/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('a POST without a body (plan reset) sends {} so the server accepts it', () async {
    SharedPreferences.setMockInitialValues({
      'dairy_jwt': 'token',
      'dairy_jwt_expiry': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch,
    });
    final sent = <http.Request>[];
    final api = ApiService(
      baseUrl: 'https://example.test',
      client: MockClient((req) async {
        sent.add(req);
        return http.Response('{"success":true,"plan":{"status":"trial"}}', 200);
      }),
    );
    await api.loadSession();
    final res = await api.resetPlanForTesting();
    expect(res['success'], true);
    expect(sent.single.url.path, '/api/dev/reset-plan');
    expect(sent.single.body, '{}'); // was "null", which the server rejected with 400
  });
}
