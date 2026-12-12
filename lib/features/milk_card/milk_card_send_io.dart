import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:dairy/core/services/whatsapp_app.dart';
import 'package:dairy/ui/app_nav.dart';

const _channel = MethodChannel('dairy/share');

Future<void> sendPdfFile(Uint8List pdf, String fileName, {required String phone, String? text}) async {
  // Must match res/xml/pdf_paths.xml so the FileProvider can share it.
  final dir = Directory('${(await getTemporaryDirectory()).path}/milk_cards');
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(pdf, flush: true);

  final digits = phone.replaceAll(RegExp(r'\D'), '');
  await _channel.invokeMethod('sendFileToWhatsApp', {
    'path': file.path,
    'phone': digits.length == 10 ? '91$digits' : digits,
    'text': text,
    'package': await whatsAppPackage(navigatorKey.currentContext), // WhatsApp or WhatsApp Business, as chosen
  });
}
