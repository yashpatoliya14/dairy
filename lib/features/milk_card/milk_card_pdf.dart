import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:pdf/pdf.dart' show PdfPageFormat;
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

  /// Milk plus other items for the month.
  final double monthBill;
  final double paid;
  final double netDue;
  final double netAdvance;
}

// Labels for the printed card. Kept here (not in T) because the card is drawn in the
// bill's language and must match the WhatsApp templates word for word.
const _labels = <String, Map<String, String>>{
  'en': {
    'title': 'MILK BILL', 'name': 'Name', 'no': 'No.', 'date': 'Date', 'liters': 'Liters',
    'amount': 'Amount', 'totalLiters': 'Total liters', 'rate': 'Rate / L', 'days': 'Delivery days',
    'milkAmount': 'Milk amount', 'summary': 'Bill summary', 'milk': 'Milk', 'monthTotal': 'This month total',
    'prevDue': 'Previous due', 'prevAdv': 'Previous advance', 'paid': 'Paid', 'balance': 'Balance due',
    'advance': 'Advance for next month', 'settled': 'Fully paid', 'scan': 'Scan & pay',
    'noDelivery': '- = no delivery', 'signature': 'Signature',
  },
  'hi': {
    'title': 'दूध बिल', 'name': 'नाम', 'no': 'क्र.', 'date': 'तारीख', 'liters': 'लीटर',
    'amount': 'राशि', 'totalLiters': 'कुल लीटर', 'rate': 'भाव / लीटर', 'days': 'डिलीवरी दिन',
    'milkAmount': 'दूध की राशि', 'summary': 'बिल सारांश', 'milk': 'दूध', 'monthTotal': 'इस महीने का कुल',
    'prevDue': 'पिछला बकाया', 'prevAdv': 'पिछला एडवांस', 'paid': 'जमा', 'balance': 'बकाया राशि',
    'advance': 'अगले महीने के लिए एडवांस', 'settled': 'पूरा भुगतान हो गया', 'scan': 'स्कैन करें और भुगतान करें',
    'noDelivery': '- = डिलीवरी नहीं', 'signature': 'हस्ताक्षर',
  },
  'gu': {
    'title': 'દૂધ બિલ', 'name': 'નામ', 'no': 'નં.', 'date': 'તારીખ', 'liters': 'લિટર',
    'amount': 'રકમ', 'totalLiters': 'કુલ લિટર', 'rate': 'ભાવ / લિટર', 'days': 'ડિલિવરી દિવસ',
    'milkAmount': 'દૂધની રકમ', 'summary': 'બિલ સારાંશ', 'milk': 'દૂધ', 'monthTotal': 'આ મહિનાનો કુલ',
    'prevDue': 'અગાઉની બાકી', 'prevAdv': 'અગાઉનો એડવાન્સ', 'paid': 'જમા', 'balance': 'બાકી રકમ',
    'advance': 'આવતા મહિના માટે એડવાન્સ', 'settled': 'સંપૂર્ણ ચૂકવાયું', 'scan': 'સ્કેન કરો અને ચૂકવો',
    'noDelivery': '- = ડિલિવરી નહીં', 'signature': 'સહી',
  },
};

const _green = Color(0xff1b4d36);
const _greenLight = Color(0xffe8f5e9);
const _line = Color(0xffd7e3dc);
const _muted = Color(0xff64748b);
const _ink = Color(0xff1f2937);
const _red = Color(0xffdc2626);

String _rs(double v) => '₹${v.toStringAsFixed(2)}';
String _l(double v) => v == v.roundToDouble() ? v.toStringAsFixed(1) : v.toStringAsFixed(2);

/// Page size in logical pixels (A5 at 72 dpi); height grows past A5 only when the bill needs it.
const _pageWidth = 420.0;
const _pageMinHeight = 595.0;
const milkCardPageConstraints = BoxConstraints(
  minWidth: _pageWidth,
  maxWidth: _pageWidth,
  minHeight: _pageMinHeight,
  maxHeight: _pageMinHeight * 3,
);

/// The printed milk card: two half-month columns like the paper card, then the bill summary.
class MilkCardPage extends StatelessWidget {
  const MilkCardPage(this.d, {super.key, this.lang = 'en', this.qr});

  final MilkCardData d;
  final String lang;

  /// Distributor's payment QR, shown next to the summary when set.
  final ui.Image? qr;

  @override
  Widget build(BuildContext context) {
    final t = _labels[lang] ?? _labels['en']!;
    final totalLiters = d.litersByDay.values.fold<double>(0, (s, v) => s + v);
    final deliveryDays = d.litersByDay.values.where((v) => v > 0).length;

    Widget cell(String text, {bool bold = false, Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.1, horizontal: 4),
          child: Text(text,
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(fontSize: 8.5, fontWeight: bold ? FontWeight.bold : null, color: color)),
        );

    Widget half(int from, int to) => Table(
          border: const TableBorder(
            horizontalInside: BorderSide(color: _line, width: 0.6),
            top: BorderSide(color: _line, width: 0.6),
            bottom: BorderSide(color: _line, width: 0.6),
          ),
          columnWidths: const {0: FlexColumnWidth(1), 1: FlexColumnWidth(1.4), 2: FlexColumnWidth(1.8)},
          children: [
            TableRow(
              decoration: const BoxDecoration(color: _green),
              children: [
                cell(t['date']!, bold: true, color: Colors.white),
                cell(t['liters']!, bold: true, color: Colors.white),
                cell(t['amount']!, bold: true, color: Colors.white),
              ],
            ),
            for (var day = from; day <= to; day++)
              TableRow(
                decoration: BoxDecoration(color: day.isEven ? const Color(0xfff7faf8) : Colors.white),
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

    Widget stat(String label, String value) => Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: _greenLight, borderRadius: BorderRadius.circular(6)),
            child: Column(children: [
              Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _green)),
              const SizedBox(height: 1),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 7.5, color: _muted)),
            ]),
          ),
        );

    Widget row(String label, String value, {Color color = _ink, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 1.5),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: 9, color: color, fontWeight: bold ? FontWeight.bold : null))),
            Text(value, style: TextStyle(fontSize: 9, color: color, fontWeight: bold ? FontWeight.bold : FontWeight.w500)),
          ]),
        );

    final settled = d.netDue <= 0 && d.netAdvance <= 0;
    final (bandColor, bandLabel, bandValue) = d.netDue > 0
        ? (_red, t['balance']!, _rs(d.netDue))
        : d.netAdvance > 0
            ? (_green, t['advance']!, _rs(d.netAdvance))
            : (_green, t['settled']!, _rs(0));

    final summary = Container(
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 8),
      decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(t['summary']!.toUpperCase(),
            style: const TextStyle(fontSize: 7.5, fontWeight: FontWeight.bold, color: _muted, letterSpacing: 0.8)),
        const SizedBox(height: 3),
        row('${t['milk']} (${_l(totalLiters)} L)', _rs(d.milkAmount)),
        for (final (name, amount) in d.otherItems) row(name, _rs(amount)),
        const Divider(color: _line, height: 7, thickness: 0.6),
        row(t['monthTotal']!, _rs(d.monthBill), bold: true),
        if (d.openingDue > 0) row('+ ${t['prevDue']}', _rs(d.openingDue), color: _red),
        if (d.openingAdvance > 0) row('- ${t['prevAdv']}', _rs(d.openingAdvance), color: _green),
        if (d.paid > 0) row('- ${t['paid']}', _rs(d.paid), color: _green),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: bandColor.withValues(alpha: 0.09),
            border: Border.all(color: bandColor.withValues(alpha: 0.35)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(children: [
            Expanded(
              child: Text(bandLabel,
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: bandColor)),
            ),
            Text(settled ? '✓' : bandValue,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: bandColor)),
          ]),
        ),
      ]),
    );

    final qrCard = qr == null
        ? null
        : Container(
            width: 118,
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(8)),
            child: Column(children: [
              Text(t['scan']!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 8, fontWeight: FontWeight.bold, color: _green)),
              const SizedBox(height: 4),
              SizedBox(width: 102, height: 102, child: RawImage(image: qr, fit: BoxFit.contain)),
              if (d.netDue > 0) ...[
                const SizedBox(height: 3),
                Text(_rs(d.netDue), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _red)),
              ],
            ]),
          );

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(18),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 8.5, color: _ink, height: 1.25),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Header band
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(color: _green, borderRadius: BorderRadius.circular(8)),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(d.dairyName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                      if (d.dairyPhone.isNotEmpty)
                        Text(d.dairyPhone, style: const TextStyle(fontSize: 8, color: Color(0xffcfe8da))),
                    ]),
                  ),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text(t['title']!,
                        style: const TextStyle(
                            fontSize: 9, fontWeight: FontWeight.bold, color: Colors.white, letterSpacing: 1.2)),
                    Text(d.monthLabel, style: const TextStyle(fontSize: 10, color: Colors.white)),
                  ]),
                ]),
              ),
              const SizedBox(height: 8),
              // Customer
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(6)),
                child: Row(children: [
                  Text('${t['name']}  ', style: const TextStyle(fontSize: 8, color: _muted)),
                  Expanded(
                    child: Text(d.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                  if (d.customerNumber.isNotEmpty)
                    Text('${t['no']} ${d.customerNumber}', style: const TextStyle(fontSize: 9, color: _muted)),
                ]),
              ),
              const SizedBox(height: 8),
              // Two half-month columns, like the paper card
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: half(1, 16)),
                const SizedBox(width: 8),
                Expanded(child: half(17, 31)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                stat(t['totalLiters']!, '${_l(totalLiters)} L'),
                stat(t['rate']!, _rs(d.rate)),
                stat(t['days']!, '$deliveryDays/${d.daysInMonth}'),
                stat(t['milkAmount']!, _rs(d.milkAmount)),
              ]),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: summary),
                if (qrCard != null) ...[const SizedBox(width: 8), qrCard],
              ]),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: Text(t['noDelivery']!, style: const TextStyle(fontSize: 7, color: _muted))),
                Column(children: [
                  Container(width: 110, height: 0.6, color: _muted),
                  const SizedBox(height: 2),
                  Text(t['signature']!, style: const TextStyle(fontSize: 7.5, color: _muted)),
                ]),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Draws [child] off screen and returns it as an image. Flutter shapes Gujarati and
/// Devanagari correctly; the pdf package does not, so the card is drawn here and embedded.
Future<ui.Image> _renderOffscreen(Widget child, {required double pixelRatio}) async {
  final boundary = RenderRepaintBoundary();
  final renderView = RenderView(
    view: WidgetsBinding.instance.platformDispatcher.views.first,
    child: boundary,
    configuration: const ViewConfiguration(logicalConstraints: milkCardPageConstraints),
  );
  final pipeline = PipelineOwner()..rootNode = renderView;
  renderView.prepareInitialFrame();
  final buildOwner = BuildOwner(focusManager: FocusManager());
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: boundary,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(_pageWidth, _pageMinHeight)),
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    ),
  ).attachToRenderTree(buildOwner);
  buildOwner
    ..buildScope(root)
    ..finalizeTree();
  pipeline
    ..flushLayout()
    ..flushCompositingBits()
    ..flushPaint();
  try {
    return await boundary.toImage(pixelRatio: pixelRatio);
  } finally {
    // Unmount the widget tree so its elements and render objects are released.
    RenderObjectToWidgetAdapter<RenderBox>(container: boundary).attachToRenderTree(buildOwner, root);
    buildOwner.finalizeTree();
    pipeline.rootNode = null;
  }
}

/// One-page PDF of the milk card in [lang] ('en', 'hi', 'gu'), with the payment [qr] when given.
Future<Uint8List> buildMilkCardPdf(MilkCardData d, {String lang = 'en', ui.Image? qr}) async {
  const scale = 3.0; // ~216 dpi: sharp when zoomed on a phone, still a small file
  final image = await _renderOffscreen(MilkCardPage(d, lang: lang, qr: qr), pixelRatio: scale);
  final png = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  final width = PdfPageFormat.a5.width;
  final height = width * image.height / image.width;
  image.dispose();

  final doc = pw.Document(title: '${d.customerName} - ${d.monthLabel}', author: d.dairyName);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat(width, height, marginAll: 0),
    build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
  ));
  return doc.save();
}

/// Where the QR code sits inside a payment-QR photo (RGBA bytes), so a GPay/PhonePe
/// card with name, logo and UPI text around it can be cropped to just the code.
/// Picks the tallest block of dark rows (text lines are short), then its widest block
/// of dark columns, plus a small quiet zone. Null when nothing square-ish is found.
/// shortcut: layout heuristic, not a QR decoder; use a real detector if odd photos crop badly.
({int left, int top, int width, int height})? qrCodeBounds(Uint8List rgba, int w, int h) {
  bool dark(int x, int y) {
    final i = (y * w + x) * 4;
    return rgba[i] * 0.299 + rgba[i + 1] * 0.587 + rgba[i + 2] * 0.114 < 110;
  }

  // Longest run of indexes where [has] is true, bridging gaps up to [maxGap].
  (int, int)? longestRun(int n, bool Function(int) has, int maxGap) {
    (int, int)? best;
    int? start;
    var last = -1;
    for (var i = 0; i <= n; i++) {
      final on = i < n && has(i);
      if (on) {
        if (start == null || i - last - 1 > maxGap) {
          if (start != null && (best == null || last - start > best.$2 - best.$1)) best = (start, last);
          start = i;
        }
        last = i;
      }
    }
    if (start != null && (best == null || last - start > best.$2 - best.$1)) best = (start, last);
    return best;
  }

  final rows = longestRun(h, (y) {
    var n = 0;
    for (var x = 0; x < w; x++) {
      if (dark(x, y) && ++n >= 3) return true;
    }
    return false;
  }, (h * 0.02).ceil());
  if (rows == null) return null;
  final cols = longestRun(w, (x) {
    for (var y = rows.$1; y <= rows.$2; y++) {
      if (dark(x, y)) return true;
    }
    return false;
  }, (w * 0.02).ceil());
  if (cols == null) return null;

  final bw = cols.$2 - cols.$1 + 1, bh = rows.$2 - rows.$1 + 1;
  final ratio = bw / bh;
  if (ratio < 0.75 || ratio > 1.33 || bh < 0.2 * (w < h ? w : h)) return null;
  final pad = (0.04 * (bw > bh ? bw : bh)).round();
  final left = (cols.$1 - pad).clamp(0, w - 1), top = (rows.$1 - pad).clamp(0, h - 1);
  final right = (cols.$2 + pad).clamp(0, w - 1), bottom = (rows.$2 + pad).clamp(0, h - 1);
  return (left: left, top: top, width: right - left + 1, height: bottom - top + 1);
}

/// [qr] cropped to the QR code itself (see [qrCodeBounds]); [qr] unchanged when not found.
Future<ui.Image> cropToQrCode(ui.Image qr) async {
  final data = await qr.toByteData(format: ui.ImageByteFormat.rawRgba);
  final b = data == null ? null : qrCodeBounds(data.buffer.asUint8List(), qr.width, qr.height);
  if (b == null) return qr;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(
    qr,
    Rect.fromLTWH(b.left.toDouble(), b.top.toDouble(), b.width.toDouble(), b.height.toDouble()),
    Rect.fromLTWH(0, 0, b.width.toDouble(), b.height.toDouble()),
    Paint()..filterQuality = FilterQuality.none,
  );
  final cropped = await recorder.endRecording().toImage(b.width, b.height);
  qr.dispose();
  return cropped;
}
