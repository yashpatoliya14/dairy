// Which WhatsApp to open on this phone: WhatsApp or WhatsApp Business (manual sends, not the API).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:dairy/ui/ui.dart';
import 'package:dairy/core/l10n/app_language.dart';

const _channel = MethodChannel('dairy/share');
const _prefKey = 'whatsapp_package';
const whatsAppNames = {'com.whatsapp': 'WhatsApp', 'com.whatsapp.w4b': 'WhatsApp Business'};

/// WhatsApp apps installed on this phone (Android only; empty elsewhere).
Future<List<String>> installedWhatsApps() async {
  try {
    return List<String>.from(await _channel.invokeMethod<List<Object?>>('whatsappApps') ?? const []);
  } catch (_) {
    return const [];
  }
}

/// The app to open: the only one installed, else the saved choice, else asks once (when [context]
/// is given). Null when none is installed or this is not Android.
Future<String?> whatsAppPackage(BuildContext? context) async {
  final apps = await installedWhatsApps();
  if (apps.length <= 1) return apps.isEmpty ? null : apps.first;
  final saved = (await SharedPreferences.getInstance()).getString(_prefKey);
  if (saved != null && apps.contains(saved)) return saved;
  if (context == null || !context.mounted) return null;
  return chooseWhatsApp(context, apps);
}

/// Asks "WhatsApp or WhatsApp Business?" and remembers the answer (Settings can change it).
Future<String?> chooseWhatsApp(BuildContext context, [List<String>? apps]) async {
  final options = apps ?? await installedWhatsApps();
  if (options.isEmpty || !context.mounted) return null;
  final picked = await showDialog<String>(
    context: context,
    builder: (ctx) => AppDialog(
      title: T.t('Open which WhatsApp?'),
      message: T.t('You can change this later in Settings.'),
      icon: LucideIcons.messageCircle,
      actions: [
        for (final p in options)
          AppButton.secondary(label: whatsAppNames[p] ?? p, onPressed: () => Navigator.of(ctx).pop(p)),
      ],
    ),
  );
  if (picked != null) await (await SharedPreferences.getInstance()).setString(_prefKey, picked);
  return picked;
}

/// Opens [phone]'s chat (digits with country code) with [text] in the chosen WhatsApp app;
/// without the native channel (web, no WhatsApp) it falls back to the whatsapp:// and wa.me links.
Future<void> openWhatsAppChat(BuildContext context, String phone, String text) async {
  final pkg = await whatsAppPackage(context);
  if (pkg != null) {
    try {
      await _channel.invokeMethod('openWhatsAppText', {'package': pkg, 'phone': phone, 'text': text});
      return;
    } catch (_) {}
  }
  final encoded = Uri.encodeComponent(text);
  var opened = false;
  try {
    opened = await launchUrl(Uri.parse('whatsapp://send?phone=$phone&text=$encoded'),
        mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened) {
    await launchUrl(Uri.parse('https://wa.me/$phone?text=$encoded'), mode: LaunchMode.externalApplication);
  }
}
