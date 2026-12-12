import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/messages/widgets/send_whatsapp_bill_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubApi extends ApiService {
  _StubApi() : super(baseUrl: 'http://localhost:3000');

  // Ledger: past due 50 + this month 210 = 260 due.
  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async =>
      {'thisMonthBill': 210, 'grossPastDue': 50, 'netBalanceDue': 260, 'netAdvance': 0};

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(
    String customerId, {
    required int year,
    required int month,
  }) async {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    return {
      'entries': [
        {'entryDate': today, 'liters': 3, 'price': 70, 'total': 210},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> getProfile() async =>
      {'dairyName': 'Shree Dairy', 'name': 'Haresh', 'phoneNumber': '9000000000'};
}

void main() {
  testWidgets('WhatsApp message sheet shows phone and template, no edit form',
      (tester) async {
    // A phone-height screen: the send buttons now sit in a fixed bar under the bill.
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SendWhatsAppBillSheet(
          api: _StubApi(),
          customer: const {
            'id': 'c1',
            'name': 'Ramesh',
            'uniqueNumber': 5,
            'phoneNumber': '9876543210',
            'defaultLiters': 1,
            'defaultPrice': 60,
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('+91 98765 43210'), findsOneWidget);
    expect(find.text('WhatsApp Message'), findsOneWidget);
    // Daily bill uses today's recorded entry, not the customer default, and the account's contact.
    expect(find.textContaining('🥛 Milk: 3 L\n💰 Rate: ₹70.00 per litre\n🧾 Amount: ₹210.00'), findsOneWidget);
    expect(find.textContaining('🚚 Distributor: Haresh (9000000000)'), findsOneWidget);

    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(find.textContaining('📌 Previous Due: ₹50.00\n✅ Total Due: ₹260.00'), findsOneWidget);
  });
}
