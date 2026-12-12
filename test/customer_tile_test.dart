import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/customers/widgets/customer_tile.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'test_scope.dart';
import 'test_theme.dart';

// The card's buttons are light hand-made ones (not Material buttons), so these check they still
// behave like the Material ones: the menu, the 48 dp touch area and the screen reader labels.
void main() {
  Future<void> pumpCard(WidgetTester tester, {double width = 400, Map<String, dynamic>? customer}) async {
    tester.view.physicalSize = Size(width * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(withProviders(MaterialApp(
      navigatorKey: navigatorKey,
      theme: testAppTheme(),
      home: Scaffold(
        body: ListView(children: [
          CustomerTile(
            customer: customer ?? const {'id': 'c1', 'name': 'Ramesh', 'uniqueNumber': '1', 'phoneNumber': '+919876543210'},
            api: ApiService(baseUrl: 'http://localhost:3000'),
            onChanged: () async {},
          ),
        ]),
      ),
    )));
  }

  testWidgets('the ⋮ menu lists the card actions and Delete asks first', (tester) async {
    await pumpCard(tester);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('More options'), findsOneWidget);
    handle.dispose();

    await tester.tap(find.byIcon(LucideIcons.moreVertical));
    await tester.pumpAndSettle();
    for (final item in ['Bill & Entries', 'WhatsApp Message', 'Edit customer', 'View customer details', 'Delete customer']) {
      expect(find.text(item), findsOneWidget);
    }
    await tester.tap(find.text('Delete customer'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Customer'), findsOneWidget); // confirm dialog, nothing deleted yet
  });

  testWidgets('Entry opens the milk sheet, also from just outside the visible button', (tester) async {
    await pumpCard(tester);
    final entry = find.text('Entry');
    expect(tester.getSize(find.ancestor(of: entry, matching: find.byType(InkWell)).first).height, 34);

    // 6 dp below the visible button: inside its 48 dp touch area.
    final box = tester.getRect(find.ancestor(of: entry, matching: find.byType(InkWell)).first);
    await tester.tapAt(Offset(box.center.dx, box.bottom + 6));
    await tester.pumpAndSettle();
    expect(find.text('Liters to add'), findsOneWidget);
  });

  testWidgets('milk already saved today: still + Entry (not the liters), and the sheet shows what was saved', (tester) async {
    await pumpCard(tester, customer: const {
      'id': 'c1', 'name': 'Ramesh', 'uniqueNumber': '1',
      'hasTodayEntry': true, 'todayLiters': 2.5, 'todayPrice': 60.0, 'todayTotal': 150.0,
    });
    expect(find.text('Entry'), findsOneWidget);
    expect(find.text('2.5 L'), findsNothing);

    await tester.tap(find.text('Entry'));
    await tester.pumpAndSettle();
    expect(find.text('Already recorded: 2.50 L'), findsOneWidget);
  });

  testWidgets('small phone: Details is an icon with its name for the screen reader', (tester) async {
    await pumpCard(tester, width: 340);
    expect(find.text('Details'), findsNothing);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Details'), findsOneWidget);
    handle.dispose();
  });
}
