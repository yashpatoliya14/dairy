import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/plans/screens/plans_screen.dart';
import 'package:dairy/features/plans/widgets/plan_widgets.dart';
import 'package:dairy/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_theme.dart';
import 'test_scope.dart';

/// Prices like the server: Starter 99, Standard 199, Custom ₹1/customer; 10% off yearly.
class _FakeApi extends ApiService {
  _FakeApi() : super(baseUrl: 'http://localhost:3000');
  final topups = <int>[];
  int resets = 0;

  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> s) async {
    final base = switch (s['tier']) { 'starter' => 99, 'standard' => 199, _ => (s['customers'] as int) - 1 };
    final yearly = s['periodMonths'] == 12;
    final period = yearly ? (base * 12 * 0.9).round() : base;
    return {
      'periodPrice': period,
      'price': period / (yearly ? 12 : 1),
      'periodSavings': yearly ? base * 12 - period : 0,
      'quota': s['tier'] == 'starter' ? 100 : s['tier'] == 'standard' ? 200 : s['customers'],
      'credit': 0,
      'payNow': period,
      'blocked': null,
    };
  }

  @override
  Future<Map<String, dynamic>> createTopupOrder(int messages) async {
    topups.add(messages);
    throw const ApiException(400, 'test: no checkout');
  }

  @override
  Future<Map<String, dynamic>> resetPlanForTesting() async {
    resets++;
    return {'success': true};
  }
}

void main() {
  late DashboardNotifier controller;
  late _FakeApi api;

  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    // Razorpay's plugin has no test implementation; checkout is never opened here.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('razorpay_flutter'), (_) async => null);
    api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    controller = appContainer.read(dashboardProvider.notifier);
  });

  Future<void> open(WidgetTester tester, Map<String, dynamic> plan, {bool messages = false}) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    controller.setPlan({...plan, 'features': const {}});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: messages ? const PlansScreen.messages() : const PlansScreen())));
    await tester.pumpAndSettle(); // entrance animations finish
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  testWidgets('monthly shows full monthly amounts; yearly shows the full yearly amount, struck list price and 10% off', (tester) async {
    await open(tester, {'status': 'trial', 'tier': null});
    expect(find.text('₹99'), findsOneWidget);
    expect(find.text('₹199'), findsOneWidget);
    expect(find.text('₹299'), findsOneWidget); // Custom: 300 customers, ₹1 each less ₹1
    expect(find.text('10% off'), findsNothing);
    expect(find.text('Pay now · ₹199'), findsOneWidget); // bottom bar: only the button
    expect(find.textContaining('for 1 month', findRichText: true), findsNothing);

    await tester.tap(find.text('Yearly'));
    await tester.pumpAndSettle();
    expect(find.text('₹1,069'), findsOneWidget); // 99 x 12 - 10%
    expect(find.text('₹2,149'), findsOneWidget); // 199 x 12 - 10%
    expect(find.text('₹3,229'), findsOneWidget); // 299 x 12 - 10%
    expect(find.text('10% off'), findsNWidgets(3));
    final struck = tester.widget<Text>(find.text('₹1,188'));
    expect(struck.style?.decoration, TextDecoration.lineThrough);
    expect(find.text('Pay now · ₹2,149'), findsOneWidget);
  });

  testWidgets('picking Custom opens the customer dropdown and prices it at ₹1 a customer less ₹1', (tester) async {
    await open(tester, {'status': 'trial', 'tier': null});
    await scrollTo(tester, find.text('Custom'));
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<int>), findsOneWidget);
    expect(find.text('Pay now · ₹299'), findsOneWidget);
    expect(find.textContaining('300 WhatsApp messages / month'), findsOneWidget);
  });

  testWidgets('plans screen has no extra-messages card: it has its own page in Settings', (tester) async {
    await open(tester, {'status': 'trial', 'tier': null});
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Need more messages?'), findsNothing);
    expect(find.text('Choose a pack'), findsNothing);
  });

  testWidgets('messages page: balance, the chosen pack sets the buy button; buying asks the server for that pack', (tester) async {
    await open(tester, {'status': 'trial', 'tier': null, 'quota': 100, 'used': 40}, messages: true);
    expect(find.widgetWithText(AppBar, 'WhatsApp messages'), findsOneWidget);
    expect(find.text('WhatsApp messages used: 40 / 100'), findsOneWidget);
    expect(find.text('Buy 500 messages · ₹125'), findsOneWidget); // default pack
    await tester.tap(find.text('1,000'));
    await tester.pumpAndSettle();
    expect(find.text('Buy 1,000 messages · ₹250'), findsOneWidget);
    await tester.tap(find.text('Buy 1,000 messages · ₹250'));
    await tester.pumpAndSettle();
    expect(api.topups, [1000]);
    expect(find.text('test: no checkout'), findsOneWidget); // server error shown, screen still usable
  });

  testWidgets('messages page after the plan has expired: no packs, renew first', (tester) async {
    await open(tester, {'status': 'expired', 'tier': null}, messages: true);
    expect(find.text('Choose a pack'), findsNothing);
    expect(find.textContaining('Buy'), findsNothing);
    expect(find.text('Your plan has ended. Renew it first, then buy extra messages.'), findsOneWidget);
    expect(find.text('Choose a plan'), findsOneWidget);
  });

  testWidgets('the testing reset button is not in normal (live) builds', (tester) async {
    await open(tester, {'status': 'active', 'tier': 'standard', 'customers': 200, 'periodMonths': 1});
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(find.text('Reset plan (testing)'), findsNothing);
    expect(api.resets, 0);
  });

  // Runs only when built like the Dev APK: flutter test --dart-define=API_BASE_URL=...
  testWidgets('Dev build: reset asks for confirmation, then resets on the server', (tester) async {
    await open(tester, {'status': 'active', 'tier': 'standard', 'customers': 200, 'periodMonths': 1});
    await scrollTo(tester, find.text('Reset plan (testing)'));
    await tester.tap(find.text('Reset plan (testing)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.resets, 0);
    await tester.tap(find.text('Reset plan (testing)'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppButton, 'Reset'));
    await tester.pumpAndSettle();
    expect(api.resets, 1);
    expect(find.text('Plan reset. Free trial started again.'), findsOneWidget);
  }, skip: !const bool.hasEnvironment('API_BASE_URL'));

  testWidgets('Settings card: trial is the Starter plan with 100 customers and 100 messages', (tester) async {
    controller.setPlan({
      'status': 'trial',
      'tier': null,
      'quota': 100,
      'used': 10,
      'features': const {},
      'trialEndsAt': DateTime.now().add(const Duration(days: 20)).toIso8601String(),
    });
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
        theme: testAppTheme(), home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));
    await tester.pumpAndSettle();
    expect(find.text('Free trial: Starter plan'), findsOneWidget);
    expect(find.textContaining('100 customers · 100 messages'), findsOneWidget);
  });

  testWidgets('Settings card: yearly plan shows its full yearly amount, one "any message" line and Change plan', (tester) async {
    controller.setPlan({
      'status': 'active',
      'tier': 'standard',
      'customers': 200,
      'periodMonths': 12,
      'price': 179.08,
      'periodPrice': 2149,
      'quota': 700,
      'used': 64,
      'features': const {'daily': true},
      'renewsAt': '2027-12-03T10:00:00Z',
    });
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
        theme: testAppTheme(), home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));
    await tester.pumpAndSettle();
    expect(find.text('₹2,149 / year', findRichText: true), findsOneWidget);
    expect(find.textContaining('200 customers · Renews on 03/12/2027'), findsOneWidget);
    expect(find.text('636 messages left'), findsOneWidget); // left over across months, no "this month"
    expect(find.text('WhatsApp messages used'), findsOneWidget);
    expect(find.text('Send any message: daily, weekly, bi-weekly or monthly'), findsOneWidget);
    expect(find.text('Change plan'), findsOneWidget);

    controller.setPlan({'status': 'expired', 'tier': null, 'quota': 0, 'used': 0, 'features': const {}});
    await tester.pumpAndSettle();
    expect(find.text('Choose a plan'), findsOneWidget);
  });
}
