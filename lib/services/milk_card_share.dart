import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'milk_card_pdf.dart';

const _channel = MethodChannel('dairy/share');

/// Builds the milk card PDF and opens WhatsApp (the customer's chat when possible) with it attached.
Future<void> sendMilkCardToWhatsApp(MilkCardData data, {required String phone, String? text}) async {
  final pdf = await buildMilkCardPdf(
    data,
    regularFont: (await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')).buffer.asUint8List(),
    boldFont: (await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')).buffer.asUint8List(),
  );
  // Must match res/xml/pdf_paths.xml so the FileProvider can share it.
  final dir = Directory('${(await getTemporaryDirectory()).path}/milk_cards');
  await dir.create(recursive: true);
  final safeName = '${data.customerName}_${data.monthLabel}'.replaceAll(RegExp(r'[^\w]+'), '_');
  final file = File('${dir.path}/MilkCard_$safeName.pdf');
  await file.writeAsBytes(pdf, flush: true);

  final digits = phone.replaceAll(RegExp(r'\D'), '');
  await _channel.invokeMethod('sendFileToWhatsApp', {
    'path': file.path,
    'phone': digits.length == 10 ? '91$digits' : digits,
    'text': text,
  });
}
