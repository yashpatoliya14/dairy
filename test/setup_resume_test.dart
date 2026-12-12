import 'dart:convert';

import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/features/auth/screens/google_setup_page.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_scope.dart';
import 'test_theme.dart';

/// An unsigned JWT with the given expiry: the app only reads exp from it.
String _jwt(DateTime exp) {
  String part(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${part({'alg': 'HS256'})}.${part({'purpose': 'google-setup', 'exp': exp.millisecondsSinceEpoch ~/ 1000})}.sig';
}

Future<ApiService> _apiWith(Map<String, dynamic> pending) async {
  SharedPreferences.setMockInitialValues({'dairy_pending_setup': jsonEncode(pending)});
  final api = ApiService(baseUrl: 'http://localhost:3000');
  await api.loadSession();
  return api;
}

void main() {
  testWidgets('closed on the Google setup page: reopening opens it again, names kept', (tester) async {
    final api = await _apiWith({
      'step': 'google',
      'setupToken': _jwt(DateTime.now().add(const Duration(days: 6))),
      'firstName': 'Ramesh',
      'lastName': 'Patel',
    });
    await tester.pumpWidget(withProviders(MaterialApp(
        navigatorKey: navigatorKey, theme: testAppTheme(), home: AuthPage(api: api))));
    await tester.pumpAndSettle();
    expect(find.byType(GoogleSetupPage), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Ramesh'), findsOneWidget);
  });

  testWidgets('an expired setup token is dropped: the login screen shows', (tester) async {
    final api = await _apiWith({
      'step': 'google',
      'setupToken': _jwt(DateTime.now().subtract(const Duration(minutes: 1))),
    });
    await tester.pumpWidget(withProviders(MaterialApp(
        navigatorKey: navigatorKey, theme: testAppTheme(), home: AuthPage(api: api))));
    await tester.pumpAndSettle();
    expect(find.byType(GoogleSetupPage), findsNothing);
    expect(api.pendingSetup, isNull);
  });

  test('log out forgets an unfinished sign-up', () async {
    final api = await _apiWith({'step': 'defaults'});
    expect(api.pendingSetup, {'step': 'defaults'});
    await api.logout();
    expect(api.pendingSetup, isNull);
    expect((await SharedPreferences.getInstance()).getString('dairy_pending_setup'), isNull);
  });
}
