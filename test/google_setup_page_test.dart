import 'package:dairy/features/auth/screens/google_setup_page.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'test_scope.dart';
import 'package:dairy/ui/app_nav.dart';

void main() {
  testWidgets('Google setup page needs a dairy name and a 10-digit mobile before saving', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final sent = <http.Request>[];
    final api = ApiService(
      baseUrl: 'https://example.test',
      client: MockClient((req) async {
        sent.add(req);
        return http.Response('{}', 200);
      }),
    );
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
      home: GoogleSetupPage(api: api, firstName: 'Ramesh', lastName: 'Patel'),
    )));
    await tester.pump();
    expect(find.text('Ramesh'), findsOneWidget); // prefilled from Google
    expect(find.text('Patel'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Required'), findsNWidgets(2)); // dairy name and mobile

    await tester.enterText(find.byType(TextFormField).at(2), 'Shree Dairy');
    await tester.enterText(find.byType(TextFormField).last, '98765');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a new Google account is created only when the setup page is submitted', (tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    final sent = <http.Request>[];
    final api = ApiService(
      baseUrl: 'https://example.test',
      client: MockClient((req) async {
        sent.add(req);
        return http.Response('{}', 200);
      }),
    );
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
      home: GoogleSetupPage(api: api, setupToken: 'setup-token', firstName: 'Ramesh'),
    )));
    await tester.pump();
    expect(sent, isEmpty); // opening the page saves nothing
    await tester.enterText(find.byType(TextFormField).at(2), 'Shree Dairy');
    await tester.enterText(find.byType(TextFormField).last, '9876543210');
    await tester.tap(find.text('Continue'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent.single.url.path, '/auth/google/complete');
    expect(sent.single.body, contains('setup-token'));
    await tester.pump(const Duration(seconds: 1));
  });
}
