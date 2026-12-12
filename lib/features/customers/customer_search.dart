/// One search rule for every customer list:
/// - a number ("5", "#5", "૫") matches the customer's assigned number exactly,
///   plus any customer whose name contains that number;
/// - plain text ("abcd") matches the name only.
bool matchesCustomerSearch(Map customer, String rawQuery) => customerSearch(rawQuery)(customer);

final _numberQuery = RegExp(r'^(?:#|no\.?\s*)?(\d+)$');
final _nonDigits = RegExp(r'\D');
final _leadingZeros = RegExp(r'^0+');

/// [matchesCustomerSearch] for one query, prepared once: use it to filter a whole list.
bool Function(Map customer) customerSearch(String rawQuery) {
  final query = normalizeDigits(rawQuery.trim().toLowerCase());
  if (query.isEmpty) return (_) => true;
  final numberQuery = _numberQuery.firstMatch(query)?.group(1);
  if (numberQuery == null) return (customer) => _nameOf(customer).contains(query);

  final wanted = _stripZeros(numberQuery);
  return (customer) {
    // leading zeros ignored so "5" also finds a customer stored as "05"
    final assigned = _assignedDigits(customer);
    return (assigned.isNotEmpty && _stripZeros(assigned) == wanted) || _nameOf(customer).contains(numberQuery);
  };
}

String _nameOf(Map customer) => normalizeDigits('${customer['name'] ?? customer['fullName'] ?? ''}'.toLowerCase());

String _assignedDigits(Map customer) => normalizeDigits(
      '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? customer['number'] ?? ''}',
    ).replaceAll(_nonDigits, '');

String _stripZeros(String digits) {
  final s = digits.replaceFirst(_leadingZeros, '');
  return s.isEmpty ? '0' : s;
}

/// [items] sorted by customer number (no number last), then by name. [customerOf] picks the
/// customer map out of an item when the items wrap it (daily lists). Each key is worked out once.
List<T> sortCustomersByNumber<T>(Iterable<T> items, {Map Function(T item)? customerOf}) {
  final keyed = [
    for (final item in items)
      (
        item: item,
        number: int.tryParse(_assignedDigits(customerOf == null ? item as Map : customerOf(item))) ?? 999999,
        name: '${(customerOf == null ? item as Map : customerOf(item))['name']}',
      ),
  ];
  keyed.sort((a, b) {
    final byNumber = a.number.compareTo(b.number);
    return byNumber != 0 ? byNumber : a.name.compareTo(b.name);
  });
  return [for (final k in keyed) k.item];
}

/// Gujarati and Hindi digits (૦-૯, ०-९) as ASCII 0-9.
String normalizeDigits(String s) {
  // Most text is plain ASCII: nothing to change.
  var ascii = true;
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) > 127) {
      ascii = false;
      break;
    }
  }
  if (ascii) return s;
  final out = StringBuffer();
  for (final rune in s.runes) {
    // ૦ is U+0AE6, ० is U+0966: both blocks run 0-9 in order.
    if (rune >= 0x0AE6 && rune <= 0x0AEF) {
      out.writeCharCode(0x30 + rune - 0x0AE6);
    } else if (rune >= 0x0966 && rune <= 0x096F) {
      out.writeCharCode(0x30 + rune - 0x0966);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}
