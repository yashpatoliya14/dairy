import 'package:flutter/services.dart';

import 'milk_card_pdf.dart';
import 'milk_card_send_io.dart' if (dart.library.js_interop) 'milk_card_send_web.dart';

/// Builds the milk card PDF and sends it: Android opens the customer's WhatsApp chat
/// with it attached; the web app opens the phone's share sheet (WhatsApp is picked there).
Future<void> sendMilkCardToWhatsApp(MilkCardData data, {required String phone, String? text}) async {
  final pdf = await buildMilkCardPdf(
    data,
    regularFont: (await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')).buffer.asUint8List(),
    boldFont: (await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')).buffer.asUint8List(),
  );
  final safeName = '${data.customerName}_${data.monthLabel}'.replaceAll(RegExp(r'[^\w]+'), '_');
  await sendPdfFile(pdf, 'MilkCard_$safeName.pdf', phone: phone, text: text);
}
