import 'package:flutter/services.dart';


import 'package:dairy/core/l10n/app_language.dart';


String formatDisplayPhoneNumber(String? raw) {
  if (raw == null) return '';
  final cleaned = raw.replaceAll(RegExp(r'[^\d+]'), '').trim();
  if (cleaned.isEmpty || cleaned == 'null') return '';
  String digits = cleaned.replaceAll(RegExp(r'[^\d]'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  if (digits.length == 10) {
    return '+91 $digits';
  }
  return cleaned.startsWith('+') ? cleaned : '+91 $cleaned';
}

class CountryDialCode {
  final String name;
  final String code;
  final String flag;

  const CountryDialCode(this.name, this.code, this.flag);
}

const List<CountryDialCode> kPopularCountries = [
  CountryDialCode('India', '+91', '🇮🇳'),
  CountryDialCode('United States', '+1', '🇺🇸'),
  CountryDialCode('United Kingdom', '+44', '🇬🇧'),
  CountryDialCode('Canada', '+1', '🇨🇦'),
  CountryDialCode('Australia', '+61', '🇦🇺'),
  CountryDialCode('UAE', '+971', '🇦🇪'),
  CountryDialCode('Saudi Arabia', '+966', '🇸🇦'),
  CountryDialCode('New Zealand', '+64', '🇳🇿'),
  CountryDialCode('Singapore', '+65', '🇸🇬'),
  CountryDialCode('Germany', '+49', '🇩🇪'),
  CountryDialCode('France', '+33', '🇫🇷'),
  CountryDialCode('Kenya', '+254', '🇰🇪'),
  CountryDialCode('South Africa', '+27', '🇿🇦'),
  CountryDialCode('Nepal', '+977', '🇳🇵'),
  CountryDialCode('Bangladesh', '+880', '🇧🇩'),
  CountryDialCode('Pakistan', '+92', '🇵🇰'),
  CountryDialCode('Direct (No code)', '', '🌐'),
];

/// Validates whether a phone input strictly follows:
/// 1. Exactly 10 digits (national 10-digit format for any country), OR
/// 2. Country-wise international format (10-15 digits total, E.164 compliant).
///
/// Strictly rejects inputs < 10 digits (such as 7 digits), > 15 digits, or invalid characters.
bool isValidCustomerPhoneNumber(String? value) {
  if (value == null) return false;
  final clean = value.trim();
  if (clean.isEmpty) return false;

  // Only allow digits, optional leading '+', and formatting characters (spaces, hyphens, parentheses)
  if (!RegExp(r'^\+?[0-9\s\-()]+$').hasMatch(clean)) return false;

  final digits = clean.replaceAll(RegExp(r'\D'), '');

  // Must have between 10 and 15 digits (ITU-T E.164 recommendation)
  if (digits.length < 10 || digits.length > 15) return false;

  // Specific check for India (+91 or starts with 91 followed by digits)
  if (clean.startsWith('+91') ||
      (clean.startsWith('91') && digits.length >= 12)) {
    final after91 = digits.startsWith('91') ? digits.substring(2) : digits;
    if (after91.length != 10) return false;
    return RegExp(r'^[6-9]\d{9}$').hasMatch(after91);
  }

  // Reject Indian numbers entered with 11 digits starting with 6-9
  if (!clean.startsWith('+') &&
      digits.length == 11 &&
      RegExp(r'^[6-9]').hasMatch(digits)) {
    return false;
  }

  // Case 1: If starts with '+', country code cannot start with '0'
  if (clean.startsWith('+')) {
    final withoutPlus = clean.substring(1).replaceAll(RegExp(r'\D'), '');
    return withoutPlus.length >= 10 && !withoutPlus.startsWith('0');
  }

  // Case 2: Exactly 10 digits (works for any country's 10-digit numbers, not restricted to India)
  if (digits.length == 10) {
    return true;
  }

  // Case 3: 11-15 digits without '+'
  return !digits.startsWith('0');
}

/// Reduces any way an Indian mobile is written ("+91 98765 43210", "919876543210",
/// "098765 43210", "98765-43210") to its 10 national digits.
/// Only strips once there are more than 10 digits, so typing "+91..." key by key
/// also ends correct: the 91 drops off as the 11th digit arrives.
String toIndianMobile(String input) {
  var digits = input.replaceAll(RegExp(r'\D'), '');
  if (digits.length > 10 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length > 10 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits.length > 10 ? digits.substring(0, 10) : digits;
}

/// Applies [toIndianMobile] while typing/pasting into a +91 phone field.
class IndianMobileInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = toIndianMobile(newValue.text);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

String buildCustomerPhoneNumber(String rawPhone, String countryCode) {
  final clean = rawPhone.trim();
  if (clean.isEmpty) return '';

  if (clean.startsWith('+')) {
    final digits = clean.substring(1).replaceAll(RegExp(r'\D'), '');
    return '+$digits';
  }

  if (countryCode == '+91') return '+91${toIndianMobile(clean)}';

  final digits = clean.replaceAll(RegExp(r'\D'), '');
  if (countryCode.isNotEmpty) {
    final prefixDigits = countryCode.replaceAll(RegExp(r'\D'), '');
    if (prefixDigits.isNotEmpty &&
        digits.startsWith(prefixDigits) &&
        digits.length > 10) {
      return '+$digits';
    }
    return '$countryCode$digits';
  }

  return digits;
}

(String, String) parseCustomerPhone(String storedPhone) {
  final clean = storedPhone.trim();
  if (clean.isEmpty) return ('+91', '');

  if (clean.startsWith('+')) {
    for (final c in kPopularCountries) {
      if (c.code.isNotEmpty && clean.startsWith(c.code)) {
        return (c.code, clean.substring(c.code.length).trim());
      }
    }
    return ('', clean);
  }

  if (clean.length == 10) {
    return ('+91', clean);
  }
  if (clean.length == 12 && clean.startsWith('91')) {
    return ('+91', clean.substring(2));
  }

  return ('', clean);
}

/// Splits a phone-book number ("+91 98765-43210", "098765 43210") into the
/// add-customer form's (country code, number field) values.
(String, String) contactPhoneToForm(String number) {
  final raw = number.replaceAll(RegExp(r'[^\d+]'), '');
  var parsed = parseCustomerPhone(raw);
  // Numbers saved without a country code are local Indian numbers.
  if (parsed.$1.isEmpty && !raw.startsWith('+')) parsed = ('+91', raw);
  return (
    parsed.$1,
    parsed.$1 == '+91' ? toIndianMobile(parsed.$2) : parsed.$2,
  );
}

String? validateCustomerPhone(
  String? value,
  String countryCode, {
  bool required = true,
}) {
  if (value == null || value.trim().isEmpty) {
    return required ? T.t('Required') : null;
  }

  final clean = value.trim();
  final digits = countryCode == '+91'
      ? toIndianMobile(clean)
      : clean.replaceAll(RegExp(r'\D'), '');

  // For India (+91 or default 10-digit mobile number)
  if (countryCode == '+91' ||
      countryCode == '91' ||
      (countryCode.isEmpty && !clean.startsWith('+'))) {
    if (digits.length != 10) {
      return T.t('Enter a valid 10-digit mobile number');
    }
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) {
      return T.t('Indian mobile numbers must start with 6, 7, 8, or 9');
    }
    return null;
  }

  final fullNumber = buildCustomerPhoneNumber(value, countryCode);
  if (!isValidCustomerPhoneNumber(fullNumber)) {
    return T.t('Enter a valid 10-digit number or country format');
  }
  return null;
}
