import 'package:dairy/main.dart';
import 'package:dairy/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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
    await tester.pumpWidget(GetMaterialApp(
      home: GoogleSetupPage(api: api, firstName: 'Ramesh', lastName: 'Patel'),
    ));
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
}
