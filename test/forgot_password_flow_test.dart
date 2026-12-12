import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dairy/features/auth/screens/forgot_password_page.dart';
import 'package:dairy/features/auth/screens/reset_password_page.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/app_nav.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  tearDown(() {
  });

  testWidgets('ForgotPasswordPage loads with email field and submit button',
      (tester) async {
    final api = ApiService(baseUrl: 'https://example.com');
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, 
        home: ForgotPasswordPage(api: api, initialEmail: 'test@example.com'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Forgot password'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('test@example.com'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Send reset code'), findsOneWidget);
  });

  testWidgets('ResetPasswordPage loads code, password, confirm and resend buttons',
      (tester) async {
    final api = ApiService(baseUrl: 'https://example.com');
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigatorKey, 
        home: ResetPasswordPage(
          api: api,
          email: 'test@example.com',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Reset password'), findsWidgets);
    expect(find.text('New password'), findsOneWidget);
    expect(find.text('Confirm new password'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Reset password'), findsOneWidget);
  });
}
