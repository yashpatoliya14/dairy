import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/painting.dart' show decodeImageFromList;
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_language.dart';
import 'milk_card_pdf.dart';
import 'milk_card_send_io.dart' if (dart.library.js_interop) 'milk_card_send_web.dart';

// shortcut: the payment QR lives only on this phone/browser; store it on the server if dairies use several devices.
const _qrKey = 'payment_qr_b64';

/// The distributor's payment QR image bytes, or null when none was added in Settings.
Future<Uint8List?> loadPaymentQr() async {
  final b64 = (await SharedPreferences.getInstance()).getString(_qrKey);
  return b64 == null ? null : base64Decode(b64);
}

/// Saves the picked QR image. Throws when the bytes are not a readable image.
Future<void> savePaymentQr(Uint8List bytes) async {
  (await decodeImageFromList(bytes)).dispose(); // reject non-images before they reach a bill
  await (await SharedPreferences.getInstance()).setString(_qrKey, base64Encode(bytes));
}

Future<void> removePaymentQr() async =>
    (await SharedPreferences.getInstance()).remove(_qrKey);

/// Builds the milk card PDF in the app language (with the payment QR when set) and sends it:
/// Android opens the customer's WhatsApp chat with it attached; the web app opens the share sheet.
Future<void> sendMilkCardToWhatsApp(MilkCardData data, {required String phone, String? text}) async {
  final qrBytes = await loadPaymentQr();
  final qr = qrBytes == null ? null : await cropToQrCode(await decodeImageFromList(qrBytes));
  final lang = Get.isRegistered<AppLanguageController>()
      ? Get.find<AppLanguageController>().language.value
      : 'en';
  final pdf = await buildMilkCardPdf(data, lang: lang, qr: qr);
  qr?.dispose();
  final safeName = '${data.customerName}_${data.monthLabel}'.replaceAll(RegExp(r'[^\w]+'), '_');
  await sendPdfFile(pdf, 'MilkCard_$safeName.pdf', phone: phone, text: text);
}
