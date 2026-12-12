import 'package:dairy/features/customers/customer_search.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ramesh = {'name': 'Ramesh Patel', 'uniqueNumber': '5', 'phoneNumber': '+919876543210'};
  final tenth = {'name': 'Suresh', 'uniqueNumber': '10'};
  final flat = {'name': 'Flat 5 Mehta', 'uniqueNumber': '22'};
  final padded = {'name': 'Kiran', 'uniqueNumber': '05'};

  bool m(Map c, String q) => matchesCustomerSearch(c, q);

  test('number searches assigned number exactly, not prefixes', () {
    expect(m(ramesh, '5'), isTrue);
    expect(m(ramesh, '#5'), isTrue);
    expect(m(ramesh, '૫'), isTrue); // Gujarati digit
    expect(m(padded, '5'), isTrue);
    expect(m(tenth, '1'), isFalse); // no prefix match: 1 must not show #10
    expect(m(tenth, '10'), isTrue);
  });

  test('number also matches a name containing it', () {
    expect(m(flat, '5'), isTrue);
    expect(m(flat, '22'), isTrue);
  });

  test('number never matches phone digits', () {
    expect(m(ramesh, '9876'), isFalse);
  });

  test('plain text matches name only', () {
    expect(m(ramesh, 'ram'), isTrue);
    expect(m(ramesh, 'RAMESH'), isTrue);
    expect(m(ramesh, 'suresh'), isFalse);
    expect(m(ramesh, ''), isTrue);
  });
}
