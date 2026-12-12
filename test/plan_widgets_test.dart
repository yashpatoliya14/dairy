import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/plans/screens/plans_screen.dart';
import 'package:dairy/features/plans/widgets/plan_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_theme.dart';
import 'test_scope.dart';
import 'package:dairy/ui/app_nav.dart';

class _FakeApi extends ApiService {
  _FakeApi() : super(baseUrl: 'http://localhost:3000');

  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) async =>
      {'periodPrice': 3050, 'price': 254.17, 'periodSavings': 538, 'quota': 600};
}

void main() {
  late DashboardNotifier controller;

  // Real glyph widths: the default test font draws every character as a full square.
  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    resetAppContainer(overrides: [apiProvider.overrideWithValue(_FakeApi())]);
    controller = appContainer.read(dashboardProvider.notifier);
  });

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
    ('trial', 'Free trial: Starter plan'),
    ('expired', 'Free trial ended'),
  ]) {
    testWidgets('plan card shows $status on a small phone', (tester) async {
      smallPhone(tester);
      controller.setPlan({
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
      await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
          theme: testAppTheme(),
          home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));

      expect(find.text(expected), findsOneWidget);
      expect(find.text('120 / 600').evaluate().length + find.text('600 / 600').evaluate().length, 1);
      if (status == 'active') expect(find.textContaining('Renews on 01/01/2027'), findsOneWidget);
      if (status == 'trial') expect(find.textContaining('5 days left'), findsOneWidget);
      if (status == 'expired') expect(find.textContaining('Limit reached'), findsOneWidget);
    });
  }

  testWidgets('an ended plan with messages left says they can still be sent', (tester) async {
    controller.setPlan({'status': 'expired', 'tier': 'standard', 'quota': 200, 'used': 80, 'features': features});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey,
        theme: testAppTheme(),
        home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));
    expect(find.textContaining('120 messages left. You can still send them'), findsOneWidget);
    expect(find.textContaining('Renew to start WhatsApp messages again'), findsNothing);
  });

  testWidgets('plans screen opens on the current plan and shows the quote', (tester) async {
    smallPhone(tester);
    controller.setPlan({'status': 'active', 'tier': 'standard', 'periodMonths': 12, 'features': features});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: const PlansScreen())));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Current plan'), 200);
    expect(find.text('Current plan'), findsOneWidget);
    // Yearly: full yearly amount, list price struck, 10% off badge; the bar is just Pay now.
    expect(find.text('₹2,149'), findsOneWidget);
    expect(find.text('₹2,388'), findsOneWidget);
    expect(find.text('10% off'), findsWidgets);
    expect(find.text('Pay now · ₹3,050'), findsOneWidget); // the server's quote
    expect(find.textContaining('You save'), findsNothing);
  });

  testWidgets('a monthly Starter plan is "Current plan" only on the Monthly tab', (tester) async {
    smallPhone(tester);
    controller.setPlan({'status': 'active', 'tier': 'starter', 'periodMonths': 1, 'features': features});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: const PlansScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Current plan'), findsOneWidget);

    await tester.tap(find.text('Yearly'));
    await tester.pumpAndSettle();
    expect(find.text('Current plan'), findsNothing);

    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.text('Current plan'), findsOneWidget);
  });

  testWidgets('no plan yet shows a loading skeleton, not an empty gap', (tester) async {
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Scaffold(body: const PlanDetailsCard()))));
    expect(find.byType(PlanSkeleton), findsOneWidget);
  });

  testWidgets('trial user: plans screen draws at once with the price fetched at app start', (tester) async {
    smallPhone(tester);
    controller.setPlan({'status': 'trial', 'tier': null, 'features': features});
    await controller.api.planQuote(appContainer.read(dashboardProvider).currentPlanSelection); // what app start does
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: const PlansScreen())));
    await tester.pump(); // first frame only: no waiting on the network

    expect(find.widgetWithText(AppBar, 'Choose a plan'), findsOneWidget);
    expect(find.text('Pay now · ₹3,050'), findsOneWidget);
    expect(find.byType(PlanSkeleton), findsNothing);
    await tester.pumpAndSettle();
  });

  for (final tier in ['starter', 'standard', 'custom']) {
    testWidgets('Change plan on an active $tier plan opens the plans screen', (tester) async {
      smallPhone(tester);
      controller.setPlan({
        'status': 'active',
        'tier': tier,
        'customers': tier == 'starter' ? 150 : 300,
        'features': tier == 'starter'
            ? {'monthly': false, 'biweekly': false, 'weekly': false, 'daily': false, 'qr': false}
            : features,
        'quota': tier == 'starter' ? 0 : 600,
        'used': 0,
        'price': 150,
        'periodMonths': 1,
        'trialEndsAt': '2026-12-29T00:00:00.000Z',
        'renewsAt': '2027-01-01T00:00:00.000Z',
      });
      await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, 
          theme: testAppTheme(),
          home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));
      await tester.ensureVisible(find.text('Change plan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change plan'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.widgetWithText(AppBar, 'Choose a plan'), findsOneWidget);
    });
  }

  testWidgets('Custom: customers from a dropdown of 300, 400, 500...; messages follow the count', (tester) async {
    smallPhone(tester);
    controller.setPlan({'status': 'active', 'tier': 'custom', 'customers': 450, 'periodMonths': 1, 'features': features});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: const PlansScreen())));
    await tester.pumpAndSettle();

    // Old 450-customer plans open on the next valid size; lower plans are hidden on Custom.
    expect(find.text('Starter'), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('500 WhatsApp messages / month'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('600 customers').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('600 WhatsApp messages / month'), findsOneWidget);
    expect(find.text('₹599'), findsOneWidget); // 600 customers: ₹1 each less ₹1
    expect(find.textContaining('₹599 / month'), findsOneWidget);
  });

  testWidgets('on Standard yearly: Starter and monthly are hidden', (tester) async {
    smallPhone(tester);
    controller.setPlan({'status': 'active', 'tier': 'standard', 'customers': 300, 'periodMonths': 12, 'features': features});
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: const PlansScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Starter'), findsNothing);
    expect(find.text('Standard'), findsWidgets);
    expect(find.text('Monthly'), findsNothing); // billing toggle hidden
  });
}

