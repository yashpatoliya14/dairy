import 'package:dairy/features/milk_card/milk_card_pdf.dart';
import 'package:dairy/features/messages/widgets/send_whatsapp_bill_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// November 2026: 2 L/day at ₹60 on days 1-20, day 21 no delivery, ghee ₹250 on day 18.
final entries = <Map>[
  for (var d = 1; d <= 20; d++)
    {'entryDate': '2026-11-${d.toString().padLeft(2, '0')}', 'liters': 2, 'price': 60, 'total': 120},
  {'entryDate': '2026-11-21', 'liters': 0, 'price': 60, 'total': 0},
];
// Opening due 500, bill 2400 + 250 = 2650, paid 1000 -> due 2150.
final summary = <String, dynamic>{
  'thisMonthBill': 2650,
  'grossPastDue': 500,
  'grossPastAdvance': 0,
  'thisMonthPaid': 1000,
  'netBalanceDue': 2150,
  'netAdvance': 0,
  'defaultPrice': 60,
  'otherItems': [
    {'entryDate': '2026-11-18', 'name': 'Ghee', 'amount': 250},
  ],
};

void main() {
  test('monthly bill matches the ledger', () {
    final f = billFigures(BillType.monthly, DateTime(2026, 11, 5), entries, summary);
    expect(f.from, DateTime(2026, 11, 1));
    expect(f.to, DateTime(2026, 11, 30));
    expect(f.liters, 40);
    expect(f.milkAmount, 2400);
    expect(f.amount, 2650);
    expect(f.rate, 60);
    expect(f.days, 20);
    expect(f.totalDue, 2150);
    expect(f.matchesLedger, isTrue);
  });

  test('weekly and bi-weekly windows end today and stay in the month', () {
    final w = billFigures(BillType.weekly, DateTime(2026, 11, 21), entries, summary);
    expect((w.from.day, w.to.day), (15, 21));
    expect(w.liters, 12); // days 15-20
    expect(w.amount, 970); // 720 milk + 250 ghee
    final b = billFigures(BillType.biweekly, DateTime(2026, 11, 10), entries, summary);
    expect((b.from.day, b.to.day), (1, 10));
    expect(b.amount, 1200);
  });

  test('daily with no entry has nothing to send; stale ledger is flagged', () {
    expect(billFigures(BillType.daily, DateTime(2026, 11, 25), entries, summary).hasEntries, isFalse);
    final stale = {...summary, 'thisMonthBill': 2530};
    expect(billFigures(BillType.monthly, DateTime(2026, 11, 1), entries, stale).matchesLedger, isFalse);
  });

  test('mixed prices give the true average rate', () {
    final mixed = [
      {'entryDate': '2026-11-01', 'liters': 1, 'price': 60, 'total': 60},
      {'entryDate': '2026-11-02', 'liters': 3, 'price': 64, 'total': 192},
    ];
    final s = {...summary, 'thisMonthBill': 252, 'otherItems': [], 'grossPastDue': 0, 'thisMonthPaid': 0, 'netBalanceDue': 252};
    expect(billFigures(BillType.monthly, DateTime(2026, 11, 1), mixed, s).rate, 63);
  });

  test('messages follow the WhatsApp templates', () {
    final f = billFigures(BillType.biweekly, DateTime(2026, 11, 21), entries, summary);
    final gu = billMessage(BillType.biweekly, f,
        lang: 'gu', customer: 'Ramesh', monthLabel: '', dairy: 'Shree', owner: 'Haresh', phone: '9876543210');
    expect(gu, contains('પખવાડિક દૂધ બિલ'));
    expect(gu, contains('07-11-2026 થી 21-11-2026'));
    // Days 7-20 at 2 L (ghee on 18), no delivery on 21, then total and balance due.
    expect(gu, contains('07-11 2 લિટર ₹120.00 | 08-11'));
    expect(gu, contains('18-11 2 લિટર ₹370.00'));
    expect(gu, contains('20-11 2 લિટર ₹120.00 | 21-11 - | કુલ 28 લિટર ₹1930.00 · બાકી ₹2150.00'));
    expect(gu, contains('🚚 વિતરક: Haresh (9876543210)'));
    expect(gu, isNot(contains('આભાર')));
    final hi = billMessage(BillType.daily, billFigures(BillType.daily, DateTime(2026, 11, 3), entries, summary),
        lang: 'hi', customer: 'Ramesh', monthLabel: '', dairy: 'Shree', owner: 'Haresh', phone: '1');
    expect(hi, contains('🏪 डेयरी: Shree\nवितरक: Haresh (1)\n\n_यह आपका आधिकारिक दूध बिल है।_'));
    final m = billMessage(BillType.monthly, billFigures(BillType.monthly, DateTime(2026, 11), entries, summary),
        lang: 'en', customer: 'Ramesh', monthLabel: 'November 2026', dairy: 'Shree', owner: 'Haresh', phone: '');
    expect(m, contains('🧾 Amount: ₹2650.00\n📌 Previous Due: ₹500.00\n✅ Total Due: ₹2150.00'));
    expect(m, contains('🚚 Distributor: Haresh\n'));
  });

  for (final lang in ['en', 'hi', 'gu']) {
    testWidgets('milk card page lays out without overflow ($lang)', (tester) async {
      final data = MilkCardData(
        dairyName: 'Shree Dairy',
        dairyPhone: '9876543210',
        customerName: 'Ramesh Patel',
        customerNumber: '12',
        monthLabel: 'November 2026',
        daysInMonth: 30,
        litersByDay: {for (var d = 1; d <= 30; d++) d: d == 21 ? 0 : 2},
        amountByDay: {for (var d = 1; d <= 30; d++) d: d == 21 ? 0 : 120},
        rate: 60,
        milkAmount: 3480,
        otherItems: [('Ghee', 250), ('Paneer', 180)],
        openingDue: 500,
        openingAdvance: 0,
        monthBill: 3910,
        paid: 1000,
        netDue: 3410,
        netAdvance: 0,
      );
      tester.view.physicalSize = const Size(420, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Same constraints the PDF renderer uses.
      await tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(constraints: milkCardPageConstraints, child: MilkCardPage(data, lang: lang)),
        ),
      ));
      expect(tester.takeException(), isNull);
      // A typical bill (2 extra items, previous due, payment) still fits one A5 page.
      expect(tester.getSize(find.byType(MilkCardPage)).height, 595);
      expect(find.text('₹3410.00'), findsOneWidget);
    });
  }
}
