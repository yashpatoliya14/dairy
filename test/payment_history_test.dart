import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/ui.dart';
import 'package:dairy/features/plans/screens/payment_history_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'test_theme.dart';

Map<String, dynamic> _plan(String id, {String status = 'paid', String? paymentId}) => {
  'orderId': id,
  'paymentId': paymentId,
  'status': status,
  'amount': 199,
  'createdAt': '2026-11-02T10:00:00Z',
  'paidAt': status == 'paid' ? '2026-11-02T10:01:00Z' : null,
  'type': 'plan',
  'tier': 'standard',
  'periodMonths': 1,
  'customers': 200,
  'renewsAt': '2026-12-02T10:01:00Z',
};

class _FakeApi extends ApiService {
  _FakeApi(this.pages, {this.fail = false}) : super(baseUrl: 'http://localhost:3000');

  final List<List<Map<String, dynamic>>> pages;
  bool fail;
  final requested = <int>[];

  @override
  Future<Map<String, dynamic>> getPaymentHistory({int page = 1}) async {
    requested.add(page);
    if (fail) throw Exception('offline');
    final items = page <= pages.length ? pages[page - 1] : <Map<String, dynamic>>[];
    return {'page': page, 'hasMore': page < pages.length, 'items': items};
  }
}

void main() {
  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  Future<void> open(WidgetTester tester, _FakeApi api) async {
    await tester.pumpWidget(
      GetMaterialApp(
        theme: testAppTheme(),
        home: PaymentHistoryScreen(api: api),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists payments in rupees with Paid / Failed / Pending pills', (tester) async {
    final api = _FakeApi([
      [
        _plan('order_1', paymentId: 'pay_1'),
        _plan('order_2', status: 'failed'),
        {
          'orderId': 'order_3',
          'status': 'pending',
          'amount': 12.5,
          'createdAt': '2026-11-03T10:00:00Z',
          'type': 'topup',
          'messages': 50,
        },
      ],
    ]);
    await open(tester, api);
    expect(find.text('Standard · Monthly · 200 customers'), findsNWidgets(2));
    expect(find.text('50 extra WhatsApp messages'), findsOneWidget);
    expect(find.text('₹199'), findsNWidgets(2));
    expect(find.text('₹12.50'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('loads the next page with Load more', (tester) async {
    final api = _FakeApi([
      [_plan('order_1')],
      [_plan('order_2', status: 'failed')],
    ]);
    await open(tester, api);
    expect(find.text('Failed'), findsNothing);
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(api.requested, [1, 2]);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('empty state, and an error state with Retry', (tester) async {
    final api = _FakeApi([[]]);
    await open(tester, api);
    expect(find.text('No payments yet'), findsOneWidget);

    final failing = _FakeApi([
      [_plan('order_1')],
    ], fail: true);
    await tester.pumpWidget(const SizedBox());
    await open(tester, failing);
    expect(find.text('Could not load payments.'), findsOneWidget);
    failing.fail = false;
    await tester.tap(find.widgetWithText(AppButton, 'Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Paid'), findsOneWidget);
  });

  testWidgets('pull to refresh reloads from page 1', (tester) async {
    final api = _FakeApi([
      [_plan('order_1')],
    ]);
    await open(tester, api);
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(api.requested, [1, 1]);
  });

  testWidgets('details sheet shows a copyable payment id', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final api = _FakeApi([
      [_plan('order_1', paymentId: 'pay_ABC')],
    ]);
    await open(tester, api);
    await tester.tap(find.byType(AppCard));
    await tester.pumpAndSettle();
    expect(find.text('pay_ABC'), findsOneWidget);
    expect(find.text('02/12/2026'), findsOneWidget); // renews on
    await tester.tap(find.byTooltip('Copy').last);
    await tester.pump();
    expect(copied, 'pay_ABC');
  });

  test('labels and amounts', () {
    expect(formatRupees(99), '₹99');
    expect(formatRupees('0.25'), '₹0.25');
    expect(
      paymentLabel({'type': 'plan', 'tier': 'custom', 'periodMonths': 12, 'customers': 300}),
      'Custom · Yearly · 300 customers',
    );
  });
}
