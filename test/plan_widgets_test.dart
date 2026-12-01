import 'package:dairy/controllers/dashboard_controller.dart';
import 'package:dairy/services/api_service.dart';
import 'package:dairy/views/plans_screen.dart';
import 'package:dairy/widgets/plan_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _FakeApi extends ApiService {
  _FakeApi() : super(baseUrl: 'http://localhost:3000');

  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) async =>
      {'periodPrice': 3050, 'price': 254.17, 'periodSavings': 538, 'quota': 600};
}

void main() {
  late DashboardController controller;

  // Real glyph widths: the default test font draws every character as a full square.
  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    Get.testMode = true;
    controller = Get.put(DashboardController(_FakeApi()));
  });
  tearDown(Get.reset);

  void smallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  final features = {'monthly': true, 'biweekly': false, 'weekly': true, 'daily': false, 'qr': false};

  for (final (status, expected) in [
    ('active', 'Standard Plan'),
    ('trial', 'Free trial (all features)'),
    ('expired', 'Free trial ended'),
  ]) {
    testWidgets('plan card shows $status on a small phone', (tester) async {
      smallPhone(tester);
      controller.plan.assignAll({
        'status': status,
        'tier': status == 'active' ? 'standard' : null,
        'customers': 300,
        'features': features,
        'quota': 600,
        'used': status == 'expired' ? 600 : 120,
        'price': 399,
        'periodMonths': 1,
        'trialEndsAt': DateTime.now().add(const Duration(days: 5)).toIso8601String(),
        'renewsAt': '2027-01-01T00:00:00.000Z',
      });
      await tester.pumpWidget(GetMaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: PlanDetailsCard(controller: controller)))));

      expect(find.text(expected), findsOneWidget);
      expect(find.text('120 / 600').evaluate().length + find.text('600 / 600').evaluate().length, 1);
      if (status == 'active') expect(find.textContaining('Renews on 1/1/2027'), findsOneWidget);
      if (status == 'trial') expect(find.textContaining('5 days left'), findsOneWidget);
      if (status == 'expired') expect(find.textContaining('Limit reached'), findsOneWidget);
    });
  }

  testWidgets('plans screen opens on the current plan and shows the quote', (tester) async {
    smallPhone(tester);
    controller.plan.assignAll({'status': 'active', 'tier': 'standard', 'periodMonths': 12, 'features': features});
    await tester.pumpWidget(GetMaterialApp(home: PlansScreen(controller: controller)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Current plan'), 200);
    expect(find.text('Current plan'), findsOneWidget);
    expect(find.textContaining('₹399', findRichText: true), findsOneWidget); // weekly carried over from the active plan
    expect(find.text('₹3050 for 1 year'), findsOneWidget);
    expect(find.textContaining('You save ₹538'), findsOneWidget);
  });
}
