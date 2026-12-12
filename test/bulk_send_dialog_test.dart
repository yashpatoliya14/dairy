import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/plans/screens/plans_screen.dart';
import 'package:dairy/features/messages/widgets/send_whatsapp_bill_sheet.dart';
import 'package:dairy/features/messages/screens/whatsapp_messaging_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_theme.dart';
import 'test_scope.dart';

String _iso(DateTime d) => d.toIso8601String().substring(0, 10);

class _FakeApi extends ApiService {
  _FakeApi() : super(baseUrl: 'http://localhost:3000');

  final sentBills = <Map<String, dynamic>>[];
  final today = DateTime.now();

  @override
  Future<Map<String, dynamic>> getDailySummary({String? date, bool showLoader = false}) async => {
        'customers': [
          for (final (id, name, phone) in [('c1', 'Ramesh', '9876543210'), ('c2', 'Suresh', '9123456780')])
            {
              'customer': {'id': id, 'name': name, 'phoneNumber': phone},
              'hasEntry': true,
              'entry': {'liters': 2, 'price': 50, 'total': 100},
              'messageLog': null,
            },
        ],
      };

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async =>
      {
        'thisMonthBill': 100,
        'grossPastDue': 0,
        'grossPastAdvance': 0,
        'thisMonthPaid': 0,
        'netBalanceDue': 100,
        'netAdvance': 0,
        'otherItems': const [],
      };

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(String customerId,
          {required int year, required int month}) async =>
      {
        'entries': [
          {'entryDate': _iso(today), 'liters': 2, 'price': 50, 'total': 100},
        ],
      };

  @override
  Future<Map<String, dynamic>> sendWhatsAppBill(Map<String, dynamic> payload) async {
    sentBills.add(payload);
    return {'messageId': 'wamid.${sentBills.length}'};
  }

  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) async =>
      {'periodPrice': 299, 'price': 299, 'periodSavings': 0, 'quota': 300};
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  late _FakeApi api;
  late DashboardNotifier controller;

  setUp(() {
    Get.testMode = true;
    api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    controller = appContainer.read(dashboardProvider.notifier);
  });
  tearDown(Get.reset);

  void plan(Map<String, bool> features) => controller.setPlan({
        'status': 'active',
        'tier': 'standard',
        'customers': 300,
        'quota': 600,
        'used': 0,
        'periodMonths': 1,
        'features': {'monthly': false, 'daily': false, 'weekly': false, 'biweekly': false, 'qr': false, ...features},
      });

  Future<void> openBulkSend(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400 * 3, 860 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(withProviders(GetMaterialApp(theme: testAppTheme(), home: WhatsAppMessagingScreen(api: api))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first); // the "Select all" checkbox
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send (2)'));
    await tester.pumpAndSettle();
  }

  testWidgets('a plan without WhatsApp bills suggests upgrading and opens the plans screen', (tester) async {
    plan({}); // e.g. Starter
    await openBulkSend(tester);

    expect(find.text('WhatsApp messages not in your plan'), findsOneWidget);
    await tester.tap(find.text('See plans'));
    await tester.pumpAndSettle();
    expect(find.byType(PlansScreen), findsOneWidget);
  });

  testWidgets('picker shows every bill kind with its icon; kinds outside the plan are locked', (tester) async {
    plan({'monthly': true, 'weekly': true}); // Standard + weekly bills
    await openBulkSend(tester);

    expect(find.text('Which bill do you want to send to 2 customers?'), findsOneWidget);
    for (final t in BillType.values) {
      expect(find.byIcon(billTypeIcons[t]!), findsOneWidget, reason: '${t.name} needs an icon');
    }
    expect(find.text('Not in your plan. Tap to upgrade.'), findsNWidgets(2)); // daily, bi-weekly

    await tester.tap(find.text('Bi-weekly'));
    await tester.pumpAndSettle();
    expect(find.text('Upgrade your plan in Settings to send this bill to your customers.'), findsOneWidget);
  });

  testWidgets('weekly bulk send sends one weekly bill per customer', (tester) async {
    plan({'monthly': true, 'weekly': true});
    await openBulkSend(tester);

    await tester.tap(find.text('Weekly'));
    await tester.pump();
    await tester.tap(find.text('Send Now'));
    await tester.pumpAndSettle();

    expect(api.sentBills.map((b) => b['to']).toSet(), {'919876543210', '919123456780'});
    expect(api.sentBills.every((b) => b['type'] == 'weekly' && b['totalAmount'] == 100), isTrue);
    expect(api.sentBills.first['days'], hasLength(1));
    expect(find.textContaining('Messages sent on WhatsApp: 2'), findsOneWidget);
  });
}
