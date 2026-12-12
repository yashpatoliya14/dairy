import 'dart:async';
import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/plans/widgets/plan_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'test_theme.dart';
import 'test_scope.dart';

class _SlowApi extends ApiService {
  _SlowApi() : super(baseUrl: 'http://localhost:3000');
  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) => Completer<Map<String, dynamic>>().future;
}

// Regression: the app theme's full-width FilledButton minimum made the Pay now button
// in the plans screen's bottom Row infinitely wide; release builds showed a blank page.
void main() {
  setUpAll(() async {
    await (FontLoader('Roboto')
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf')))
        .load();
  });
  // The app caps text scale at 1.3.
  for (final scale in [1.0, 1.3]) {
  testWidgets('Change plan lays out with the app theme while the price loads (text $scale)', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    Get.testMode = true;
    resetAppContainer(overrides: [apiProvider.overrideWithValue(_SlowApi())]);
    final c = appContainer.read(dashboardProvider.notifier);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    c.setPlan({
      'status': 'active', 'tier': 'standard', 'customers': 300, 'quota': 300, 'used': 0, 'price': 299,
      'periodMonths': 1, 'renewsAt': '2027-01-01T00:00:00.000Z', 'trialEndsAt': '2026-12-29T00:00:00.000Z',
      'features': {'monthly': true, 'biweekly': false, 'weekly': false, 'daily': false, 'qr': false},
    });
    await tester.pumpWidget(withProviders(GetMaterialApp(theme: testAppTheme(), home: Scaffold(body: SingleChildScrollView(child: const PlanDetailsCard())))));
    await tester.ensureVisible(find.text('Change plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change plan'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Pick the plan that fits your dairy'), findsOneWidget);
    expect(find.text('Pay now'), findsOneWidget);
    Get.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.reset();
  });
  }
}
