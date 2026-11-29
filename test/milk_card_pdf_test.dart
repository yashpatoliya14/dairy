import 'dart:io';

import 'package:dairy/services/milk_card_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('builds a one-page milk card PDF', () async {
    final liters = {for (var d = 7; d <= 30; d++) d: d == 12 ? 0.0 : (d.isEven ? 11.0 : 6.5)};
    final pdf = await buildMilkCardPdf(
      MilkCardData(
        dairyName: 'Shree Krishna Dairy',
        dairyPhone: '+91 98765 43210',
        customerName: 'Ramesh Patel',
        customerNumber: '12',
        monthLabel: 'November 2026',
        daysInMonth: 30,
        litersByDay: liters,
        amountByDay: liters.map((k, v) => MapEntry(k, v * 60)),
        rate: 60,
        milkAmount: liters.values.fold(0.0, (s, v) => s + v) * 60,
        otherItems: const [('Ghee', 650)],
        openingDue: 0,
        openingAdvance: 1775,
        monthBill: 12045,
        paid: 9450,
        netDue: 820,
        netAdvance: 0,
      ),
      regularFont: File('assets/fonts/NotoSans-Regular.ttf').readAsBytesSync(),
      boldFont: File('assets/fonts/NotoSans-Bold.ttf').readAsBytesSync(),
    );
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    final out = Platform.environment['MILK_CARD_OUT'];
    if (out != null) File(out).writeAsBytesSync(pdf);
  });
}
