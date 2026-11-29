import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One month of a customer's milk card, ready to render.
class MilkCardData {
  MilkCardData({
    required this.dairyName,
    required this.dairyPhone,
    required this.customerName,
    required this.customerNumber,
    required this.monthLabel,
    required this.daysInMonth,
    required this.litersByDay,
    required this.amountByDay,
    required this.rate,
    required this.milkAmount,
    required this.otherItems,
    required this.openingDue,
    required this.openingAdvance,
    required this.monthBill,
    required this.paid,
    required this.netDue,
    required this.netAdvance,
  });

  final String dairyName;
  final String dairyPhone;
  final String customerName;
  final String customerNumber;
  final String monthLabel;
  final int daysInMonth;

  /// day -> liters; a missing day means no entry, 0 means no delivery.
  final Map<int, double> litersByDay;
  final Map<int, double> amountByDay;
  final double rate;
  final double milkAmount;

  /// (name, amount) for ghee, paneer, ...
  final List<(String, double)> otherItems;
  final double openingDue;
  final double openingAdvance;
  final double monthBill;
  final double paid;
  final double netDue;
  final double netAdvance;
}

const _green = PdfColor.fromInt(0xff1b4d36);
const _greenLight = PdfColor.fromInt(0xffe8f5e9);
const _line = PdfColor.fromInt(0xffd7e3dc);
const _muted = PdfColor.fromInt(0xff64748b);
const _red = PdfColor.fromInt(0xffdc2626);

String _rs(double v) => '₹${v.toStringAsFixed(2)}';
String _l(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toStringAsFixed(2);

/// Modern take on the paper "dudh nu card": two half-month columns, totals, balance.
Future<Uint8List> buildMilkCardPdf(
  MilkCardData d, {
  required Uint8List regularFont,
  required Uint8List boldFont,
}) {
  final theme = pw.ThemeData.withFont(
    base: pw.Font.ttf(regularFont.buffer.asByteData()),
    bold: pw.Font.ttf(boldFont.buffer.asByteData()),
  );
  final totalLiters = d.litersByDay.values.fold<double>(0, (s, v) => s + v);
  final deliveryDays = d.litersByDay.values.where((v) => v > 0).length;

  pw.Widget cell(String text, {bool bold = false, PdfColor? color, pw.TextAlign align = pw.TextAlign.center}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.6, horizontal: 4),
        child: pw.Text(text,
            textAlign: align,
            style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : null, color: color)),
      );

  pw.Widget half(int from, int to) => pw.Table(
        border: const pw.TableBorder(
          horizontalInside: pw.BorderSide(color: _line, width: 0.6),
          top: pw.BorderSide(color: _line, width: 0.6),
          bottom: pw.BorderSide(color: _line, width: 0.6),
        ),
        columnWidths: const {
          0: pw.FlexColumnWidth(1),
          1: pw.FlexColumnWidth(1.4),
          2: pw.FlexColumnWidth(1.8),
        },
        children: [
          pw.TableRow(
            decoration: const pw.BoxDecoration(color: _green),
            children: [
              cell('Date', bold: true, color: PdfColors.white),
              cell('Liters', bold: true, color: PdfColors.white),
              cell('Amount', bold: true, color: PdfColors.white),
            ],
          ),
          for (var day = from; day <= to; day++)
            pw.TableRow(
              decoration: pw.BoxDecoration(color: day.isEven ? const PdfColor.fromInt(0xfff7faf8) : PdfColors.white),
              children: day > d.daysInMonth
                  ? [cell(''), cell(''), cell('')]
                  : [
                      cell('$day', bold: true),
                      d.litersByDay[day] == null
                          ? cell('')
                          : d.litersByDay[day] == 0
                              ? cell('-', color: _red)
                              : cell(_l(d.litersByDay[day]!)),
                      cell(d.amountByDay[day] == null || d.amountByDay[day] == 0 ? '' : _rs(d.amountByDay[day]!),
                          color: _muted),
                    ],
            ),
        ],
      );

  pw.Widget stat(String label, String value) => pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 7),
          margin: const pw.EdgeInsets.symmetric(horizontal: 3),
          decoration: pw.BoxDecoration(color: _greenLight, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(children: [
            pw.Text(value, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _green)),
            pw.SizedBox(height: 2),
            pw.Text(label, style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
          ]),
        ),
      );

  pw.Widget row(String label, String value, {PdfColor? color, bool bold = false, double size = 9.5}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Text(label, style: pw.TextStyle(fontSize: size, color: color, fontWeight: bold ? pw.FontWeight.bold : null)),
          pw.Text(value, style: pw.TextStyle(fontSize: size, color: color, fontWeight: bold ? pw.FontWeight.bold : null)),
        ]),
      );

  final doc = pw.Document(title: '${d.customerName} - ${d.monthLabel}', author: d.dairyName);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a5,
    margin: const pw.EdgeInsets.all(18),
    theme: theme,
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      // Header band
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: pw.BoxDecoration(color: _green, borderRadius: pw.BorderRadius.circular(8)),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(d.dairyName, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
            if (d.dairyPhone.isNotEmpty)
              pw.Text(d.dairyPhone, style: const pw.TextStyle(fontSize: 8, color: PdfColor.fromInt(0xffcfe8da))),
          ]),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('MILK CARD', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white, letterSpacing: 1.5)),
            pw.Text(d.monthLabel, style: const pw.TextStyle(fontSize: 10, color: PdfColors.white)),
          ]),
        ]),
      ),
      pw.SizedBox(height: 8),
      // Customer
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(6)),
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.RichText(text: pw.TextSpan(children: [
            const pw.TextSpan(text: 'Name  ', style: pw.TextStyle(fontSize: 8, color: _muted)),
            pw.TextSpan(text: d.customerName, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
          ])),
          if (d.customerNumber.isNotEmpty)
            pw.Text('No. ${d.customerNumber}', style: const pw.TextStyle(fontSize: 9, color: _muted)),
        ]),
      ),
      pw.SizedBox(height: 8),
      // Two half-month columns, like the paper card
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(child: half(1, 16)),
        pw.SizedBox(width: 8),
        pw.Expanded(child: half(17, 31)),
      ]),
      pw.SizedBox(height: 8),
      pw.Row(children: [
        stat('Total Liters', '${_l(totalLiters)} L'),
        stat('Rate / L', _rs(d.rate)),
        stat('Delivery Days', '$deliveryDays/${d.daysInMonth}'),
        stat('Milk Amount', _rs(d.milkAmount)),
      ]),
      pw.SizedBox(height: 8),
      // Balance
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line), borderRadius: pw.BorderRadius.circular(6)),
        child: pw.Column(children: [
          for (final (name, amount) in d.otherItems) row(name, _rs(amount), color: _muted),
          if (d.openingDue > 0) row('Previous due', _rs(d.openingDue), color: _red),
          if (d.openingAdvance > 0) row('Previous advance', '- ${_rs(d.openingAdvance)}', color: _green),
          row('This month bill', _rs(d.monthBill)),
          row('Paid (Jama)', '- ${_rs(d.paid)}', color: _green),
          pw.Divider(color: _line, height: 8),
          d.netAdvance > 0
              ? row('Advance (next month)', _rs(d.netAdvance), color: _green, bold: true, size: 12)
              : row('Balance (Baki)', _rs(d.netDue), color: d.netDue > 0 ? _red : _green, bold: true, size: 12),
        ]),
      ),
      pw.Spacer(),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text('- = no delivery', style: const pw.TextStyle(fontSize: 7, color: _muted)),
        pw.Column(children: [
          pw.Container(width: 110, height: 0.6, color: _muted),
          pw.SizedBox(height: 2),
          pw.Text('Signature', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
        ]),
      ]),
    ]),
  ));
  return doc.save();
}
