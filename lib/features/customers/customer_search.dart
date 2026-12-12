/// One search rule for every customer list:
/// - a number ("5", "#5", "૫") matches the customer's assigned number exactly,
///   plus any customer whose name contains that number;
/// - plain text ("abcd") matches the name only.
bool matchesCustomerSearch(Map customer, String rawQuery) {
  final query = normalizeDigits(rawQuery.trim().toLowerCase());
  if (query.isEmpty) return true;

  final name = normalizeDigits('${customer['name'] ?? customer['fullName'] ?? ''}'.toLowerCase());
  final numberQuery = RegExp(r'^(?:#|no\.?\s*)?(\d+)$').firstMatch(query)?.group(1);
  if (numberQuery == null) return name.contains(query);

  final assigned = normalizeDigits(
    '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? customer['number'] ?? ''}',
  ).replaceAll(RegExp(r'\D'), '');
  // leading zeros ignored so "5" also finds a customer stored as "05"
  final sameNumber = assigned.isNotEmpty && _stripZeros(assigned) == _stripZeros(numberQuery);
  return sameNumber || name.contains(numberQuery);
}

String _stripZeros(String digits) {
  final s = digits.replaceFirst(RegExp(r'^0+'), '');
  return s.isEmpty ? '0' : s;
}

/// Gujarati and Hindi digits (૦-૯, ०-९) as ASCII 0-9.
String normalizeDigits(String s) {
  const digits = {
    '૦': '0', '૧': '1', '૨': '2', '૩': '3', '૪': '4',
    '૫': '5', '૬': '6', '૭': '7', '૮': '8', '૯': '9',
    '०': '0', '१': '1', '२': '2', '३': '3', '४': '4',
    '५': '5', '६': '6', '७': '7', '८': '8', '९': '9',
  };
  return s.split('').map((c) => digits[c] ?? c).join();
}
