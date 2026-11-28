import 'package:dairy/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('toIndianMobile strips +91 / 91 / 0 prefixes and formatting', () {
    expect(toIndianMobile('+91 98765 43210'), '9876543210');
    expect(toIndianMobile('+919876543210'), '9876543210');
    expect(toIndianMobile('919876543210'), '9876543210');
    expect(toIndianMobile('09876543210'), '9876543210');
    expect(toIndianMobile('98765-43210'), '9876543210');
    expect(toIndianMobile('9876543210'), '9876543210');
    // a real number that itself starts with 91 is kept
    expect(toIndianMobile('9198765432'), '9198765432');
    expect(toIndianMobile('98765'), '98765');
  });

  test('formatter ends correct when "+91..." is typed key by key', () {
    final f = IndianMobileInputFormatter();
    var value = TextEditingValue.empty;
    for (final ch in '+919876543210'.split('')) {
      value = f.formatEditUpdate(value, TextEditingValue(text: value.text + ch));
    }
    expect(value.text, '9876543210');
  });

  test('buildCustomerPhoneNumber stores +91 with exactly 10 digits', () {
    expect(buildCustomerPhoneNumber('9876543210', '+91'), '+919876543210');
    expect(buildCustomerPhoneNumber('09876543210', '+91'), '+919876543210');
    expect(buildCustomerPhoneNumber('+91 98765 43210', '+91'), '+919876543210');
  });
}
