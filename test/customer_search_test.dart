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

  test('Gujarati and Hindi digits become ASCII, other text is unchanged', () {
    expect(normalizeDigits('૧૨ - १२ - 12'), '12 - 12 - 12');
    expect(normalizeDigits('રમેશ ૫'), 'રમેશ 5');
    expect(normalizeDigits('Ramesh'), 'Ramesh');
  });

  test('sort by customer number (none last), then name; wrapped items too', () {
    final list = [
      {'name': 'B', 'uniqueNumber': '10'},
      {'name': 'No number'},
      {'name': 'Z', 'uniqueNumber': '૨'},
      {'name': 'A', 'uniqueNumber': '10'},
      {'name': 'C', 'customerNumber': '#3'},
    ];
    expect(sortCustomersByNumber(list).map((c) => c['name']), ['Z', 'C', 'A', 'B', 'No number']);
    final wrapped = [for (final c in list) {'customer': c}];
    expect(
      sortCustomersByNumber(wrapped, customerOf: (i) => i['customer'] as Map).map((i) => (i['customer'] as Map)['name']),
      ['Z', 'C', 'A', 'B', 'No number'],
    );
  });
}
