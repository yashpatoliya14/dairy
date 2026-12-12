import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/features/settings/screens/profile_page.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_scope.dart';
import 'test_theme.dart';

class _Api extends ApiService {
  _Api() : super(baseUrl: 'http://localhost:3000');
  int deletes = 0;

  @override
  Future<Map<String, dynamic>> getProfile() async =>
      {'firstName': 'Ramesh', 'lastName': 'Patel', 'email': 'r@x.com', 'dairyName': 'Shree Dairy'};

  @override
  Future<void> deleteAccount() async => deletes++;
}

void main() {
  testWidgets('Delete account asks first, then deletes and opens the login screen', (tester) async {
    tester.view.physicalSize = const Size(400 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final api = _Api();
    await tester.pumpWidget(withProviders(MaterialApp(
        navigatorKey: navigatorKey, theme: testAppTheme(), home: ProfilePage(api: api))));
    await tester.pumpAndSettle();

    final tile = find.text('Delete account');
    await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Delete account?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.deletes, 0);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account').last); // the dialog's button
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(api.deletes, 1);
    expect(find.byType(AuthPage), findsOneWidget);
  });
}
