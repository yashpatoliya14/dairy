

import 'package:dairy/core/l10n/app_language.dart';


bool isValidEmail(String email) {
  final trimmed = email.trim().toLowerCase();
  final regex = RegExp(
    r'^[a-zA-Z0-9.!#$%&’*+/=?^_`{|}~-]+@[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?(?:\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)+$',
  );
  if (!regex.hasMatch(trimmed)) return false;

  final parts = trimmed.split('@');
  if (parts.length != 2) return false;
  final local = parts[0];
  final domain = parts[1];

  if (local.isEmpty || local.length > 64) return false;
  if (domain.isEmpty || domain.length > 255) return false;
  if (local.contains('..') || domain.contains('..')) return false;

  final domainLabels = domain.split('.');
  if (domainLabels.length < 2) return false;
  final tld = domainLabels.last;
  if (tld.length < 2 || !RegExp(r'^[a-zA-Z]+$').hasMatch(tld)) return false;

  // Reject typos where numbers precede domain provider, like "426gmail.com"
  for (final label in domainLabels) {
    if (RegExp(r'^\d+[a-zA-Z]+$').hasMatch(label)) {
      return false;
    }
  }

  return true;
}

String? requiredField(String? value) =>
    value == null || value.trim().isEmpty ? 'Required' : null;

String? strongPasswordError(String? value) {
  if (value == null || value.length < 6) {
    return T.t('Use at least 6 characters');
  }
  if (!RegExp(r'\d').hasMatch(value)) {
    return T.t('Include at least 1 number');
  }
  if (!RegExp(r'[^A-Za-z0-9]').hasMatch(value)) {
    return T.t('Include at least 1 special character');
  }
  return null;
}

String? numberField(String? value) {
  if (value == null || value.trim().isEmpty) return T.t('Required');
  final number = double.tryParse(value.trim());
  if (number == null || !number.isFinite) return T.t('Enter a valid number');
  return number < 0 ? 'Cannot be negative' : null;
}
