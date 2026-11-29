import 'package:dairy/services/api_service.dart';
import 'package:dairy/widgets/send_whatsapp_bill_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubApi extends ApiService {
  _StubApi() : super(baseUrl: 'http://localhost:3000');

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async =>
      {'thisMonthBill': 300, 'pastMonthsDue': 50};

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
}

void main() {
  testWidgets('WhatsApp message sheet shows phone and template, no edit form',
      (tester) async {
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
    // Daily template uses today's recorded entry, not the customer default.
    expect(find.textContaining('3.0 L @ ₹70.00/L'), findsOneWidget);

    await tester.tap(find.text('Monthly Bill Statement'));
    await tester.pumpAndSettle();
    expect(find.textContaining('MILK BILL STATEMENT'), findsOneWidget);
  });
}
