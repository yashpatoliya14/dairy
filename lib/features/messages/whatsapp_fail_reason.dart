import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';

/// Plain words for a failed WhatsApp send, so the dairy owner never sees server or Meta jargon.
String whatsAppFailReason(Object? raw) {
  if (raw is ApiException && raw.statusCode == 0) {
    return T.t('No internet. Please check your connection and try again.');
  }
  final text = '${raw ?? ''}'.replaceFirst('Exception: ', '').trim();
  // Our own plan limits are already plain ("Your WhatsApp messages are used up...").
  if ((raw is ApiException && raw.statusCode == 403) || text.contains('used up')) return text;
  final lower = text.toLowerCase();
  if (lower.contains('mobile number') || lower.contains('phone number')) {
    return T.t("This customer's mobile number is not correct. Please check it.");
  }
  if (lower.contains('131026') || lower.contains('undeliverable') || lower.contains('incapable')) {
    return T.t('This number may not be on WhatsApp.');
  }
  return T.t('Please try again after some time.');
}
