import 'package:dairy/core/utils/phone.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone-book numbers fill the add-customer phone field', () {
    expect(contactPhoneToForm('+91 98765 43210'), ('+91', '9876543210'));
    expect(contactPhoneToForm('+919876543210'), ('+91', '9876543210'));
    expect(contactPhoneToForm('98765-43210'), ('+91', '9876543210'));
    expect(contactPhoneToForm('098765 43210'), ('+91', '9876543210'));
    expect(contactPhoneToForm('919876543210'), ('+91', '9876543210'));
    expect(contactPhoneToForm('+1 (415) 555-0100').$2, '4155550100');
  });
}
