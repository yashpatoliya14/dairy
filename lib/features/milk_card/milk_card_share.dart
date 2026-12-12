import 'dart:typed_data';

import 'package:flutter/painting.dart' show decodeImageFromList;
import 'package:get/get.dart';

import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/milk_card/milk_card_pdf.dart';
import 'package:dairy/features/milk_card/milk_card_send_io.dart' if (dart.library.js_interop) 'package:dairy/features/milk_card/milk_card_send_web.dart';

/// The signed-in account's ApiService (payment QR is saved on the server per account).
ApiService? get _api => Get.isRegistered<DashboardController>() ? Get.find<DashboardController>().api : null;

/// This account's payment QR image bytes, or null when none was added in Settings.
/// Never throws: the QR is optional on bills, so a failed load just means no QR.
Future<Uint8List?> loadPaymentQr() async {
  try {
    return await _api?.getPaymentQr();
  } catch (_) {
    return null;
  }
}

/// Saves the picked QR image for this account. Throws when the bytes are not a readable image.
Future<void> savePaymentQr(Uint8List bytes) async {
  (await decodeImageFromList(bytes)).dispose(); // reject non-images before they reach a bill
  final api = _api;
  if (api == null) throw StateError('Not signed in');
  await api.setPaymentQr(bytes);
}

Future<void> removePaymentQr() async => _api?.setPaymentQr(null);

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
