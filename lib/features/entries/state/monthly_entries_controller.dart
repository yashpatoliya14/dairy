import 'package:get/get.dart';
import 'dart:async';
import 'dart:developer' as developer;

import 'package:dairy/core/api/api_service.dart';

/// Snapshot of a previous entry value used for undo operations.
class UndoSnapshot {
  UndoSnapshot({
    required this.customerId,
    required this.entryDate,
    required this.wasNew,
    this.previousLiters,
    this.previousPrice,
    this.previousTotal,
    this.entryId,
  });

  final String customerId;
  final String entryDate;
  final bool wasNew;
  final double? previousLiters;
  final double? previousPrice;
  final double? previousTotal;
  String? entryId;

  @override
  String toString() =>
      'UndoSnapshot(date=$entryDate, wasNew=$wasNew, prev=$previousLiters)';
}

class MonthlyEntriesController extends GetxController {
  MonthlyEntriesController(this.api);

  final ApiService api;

  // Customer state
  final customer = Rxn<Map<String, dynamic>>();
  String get customerId =>
      '${customer.value?['id'] ?? customer.value?['cid'] ?? ''}'.trim();
  String get customerName =>
      '${customer.value?['name'] ?? customer.value?['fullName'] ?? ''}';
  String get customerNumber =>
      '${customer.value?['uniqueNumber'] ?? customer.value?['customerNumber'] ?? '—'}';
  String get customerPhone =>
      '${customer.value?['phoneNumber'] ?? customer.value?['phone'] ?? ''}'.trim();
  double get customerDefaultLiters =>
      _asDouble(customer.value?['liters'], 1.0);
  double get customerDefaultPrice =>
      _asDouble(customer.value?['price'], 0.0);

  // Dairy & Distributor profile
  final dairyName = 'Dairy Desk'.obs;
  final distributorName = ''.obs;
  final distributorPhone = ''.obs;

  // Month state
  final selectedYear = DateTime.now().year.obs;
  final selectedMonth = DateTime.now().month.obs;

  // Data state
  final loading = false.obs;
  final error = ''.obs;
  final entries = <Map<String, dynamic>>[].obs;
  final daysInMonth = 30.obs;
  final totalLiters = 0.0.obs;
  final totalAmount = 0.0.obs;
  final entriesCount = 0.obs;

  // Delivery statistics for professional bill
  int get activeDeliveryDays =>
      entries.where((e) => _asDouble(e['liters'], 0) > 0).length;

  int get zeroDeliveryDays =>
      entries.where((e) => _asDouble(e['liters'], -1) == 0).length;

  /// Effective rate shown for customer reference.
  /// Note: The bill itself is ALWAYS computed by summing daily entry totals,
  /// never by multiplying total liters by an average rate.
  double get effectiveRate {
    if (customerDefaultPrice > 0) {
      return customerDefaultPrice;
    }
    if (entries.isNotEmpty) {
      final firstPrice = _asDouble(entries.first['price'], 0.0);
      if (firstPrice > 0 &&
          entries.every((e) => _asDouble(e['price'], 0.0) == firstPrice)) {
        return firstPrice;
      }
    }
    if (totalLiters.value > 0 && milkBillAmount > 0) {
      return double.parse(
          (milkBillAmount / totalLiters.value).toStringAsFixed(2));
    }
    return customerDefaultPrice;
  }

  /// Non-milk purchases (ghee, paneer...) for the month, from the bill summary.
  final otherItems = <Map<String, dynamic>>[].obs;

  double get otherItemsTotal => double.parse(
        otherItems
            .fold<double>(0, (sum, i) => sum + _asDouble(i['amount'], 0.0))
            .toStringAsFixed(2),
      );

  /// Full bill for the month: milk plus other items. Payments and dues use this.
  double get billTotalAmount =>
      double.parse((milkBillAmount + otherItemsTotal).toStringAsFixed(2));

  /// Milk-only amount.
  /// Computed as the exact sum of all entry totals for the billing period.
  /// Never calculated from an average per-liter rate or approximate multiplication.
  double get milkBillAmount {
    if (entries.isNotEmpty) {
      double sum = 0.0;
      for (final e in entries) {
        final total = _asDouble(e['total'], -1.0);
        if (total >= 0) {
          sum += total;
        } else {
          final l = _asDouble(e['liters'], 0.0);
          final p = _asDouble(e['price'], customerDefaultPrice);
          sum += double.parse((l * p).toStringAsFixed(2));
        }
      }
      return double.parse(sum.toStringAsFixed(2));
    }
    return double.parse(totalAmount.value.toStringAsFixed(2));
  }

  double get averageDailyLiters {
    final active = activeDeliveryDays;
    return active > 0 ? (totalLiters.value / active) : 0.0;
  }

  // Saving state
  final saving = false.obs;

  // Undo stack (most recent first)
  final undoStack = <UndoSnapshot>[].obs;
  static const int maxUndoHistory = 10;

  // Quantity increment
  final increment = 0.5;

  // Payment state
  final paymentReceived = 0.0.obs;
  final paymentNote = ''.obs;
  final paymentDate = Rxn<DateTime>();
  final hasPayment = false.obs;

  // Past months ledger & net settlement state
  final grossPastDue = 0.0.obs;
  final grossPastAdvance = 0.0.obs;
  final pastMonthsDue = 0.0.obs;
  final pastMonthsBreakdown = <String>[].obs;
  final netBalanceDue = 0.0.obs;
  final netAdvance = 0.0.obs;

  @override
  void onInit() {
    super.onInit();
    api.addPaymentChangeListener(_handleExternalPaymentChange);
    _deliveries = api.deliveredEntries.listen(_onEntryDelivered);
  }

  StreamSubscription<Map<String, dynamic>>? _deliveries;

  /// Last month payload from the server (before queued entries are laid over it).
  Map<String, dynamic>? _serverMonth;
  String _serverMonthKey = '';
  String get _monthKey => '$customerId|${selectedYear.value}|${selectedMonth.value}';

  /// The server saved an entry for this customer: put its numbers into the month copy
  /// and refresh the bill, which the server calculates.
  void _onEntryDelivered(Map<String, dynamic> saved) {
    if (saved['customerId'] != customerId) return;
    final month = _serverMonth;
    if (month != null && _serverMonthKey == _monthKey) {
      _serverMonth = _withEntry(month, '${saved['entryDate']}',
          (old) => {...?old, 'entryDate': saved['entryDate'], 'liters': saved['liters'], 'price': saved['price'], 'total': saved['total']});
      _showMonth();
    }
    unawaited(loadBillSummary());
  }

  @override
  void onClose() {
    api.removePaymentChangeListener(_handleExternalPaymentChange);
    _deliveries?.cancel();
    super.onClose();
  }

  void _handleExternalPaymentChange(String cid, int y, int m) {
    if (cid == customerId && y == selectedYear.value && m == selectedMonth.value) {
      loadPayment();
      loadBillSummary();
    }
  }

  /// Set the customer and load the current month's data.
  Future<void> setCustomer(Map<String, dynamic> c) async {
    customer.value = c;
    selectedYear.value = DateTime.now().year;
    selectedMonth.value = DateTime.now().month;
    loadProfile();
    await loadMonth();
  }

  /// Load distributor / dairy profile if session is present.
  /// Reload latest customer details (default price/liters) from server.
  Future<void> refreshCustomer() async {
    if (customerId.isEmpty) return;
    try {
      final list = await api.getCustomers();
      for (final c in list) {
        if ('${c['id']}'.trim() == customerId) {
          customer.value = c;
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> loadProfile() async {
    if (!api.hasSession) return;
    try {
      final p = await api.getProfile();
      if (p['dairyName'] != null && '${p['dairyName']}'.trim().isNotEmpty) {
        dairyName.value = '${p['dairyName']}';
      }
      if (p['name'] != null && '${p['name']}'.trim().isNotEmpty) {
        distributorName.value = '${p['name']}';
      }
      if (p['phoneNumber'] != null && '${p['phoneNumber']}'.trim().isNotEmpty) {
        distributorPhone.value = '${p['phoneNumber']}';
      }
    } catch (_) {
      // Graceful fallback to default values
    }
  }

  /// Navigate to the previous month.
  void previousMonth() {
    if (selectedMonth.value == 1) {
      selectedMonth.value = 12;
      selectedYear.value -= 1;
    } else {
      selectedMonth.value -= 1;
    }
    loadMonth();
  }

  /// Navigate to the next month.
  void nextMonth() {
    if (selectedMonth.value == 12) {
      selectedMonth.value = 1;
      selectedYear.value += 1;
    } else {
      selectedMonth.value += 1;
    }
    loadMonth();
  }

  /// Set month/year directly.
  void setMonthYear(int year, int month) {
    selectedYear.value = year;
    selectedMonth.value = month;
    loadMonth();
  }

  /// Load entries for the selected month.
  Future<void> loadMonth() async {
    if (customerId.isEmpty) return;
    final cached = api.cachedMonth(customerId, selectedYear.value, selectedMonth.value);
    // The cache is dropped when an entry is sent; the copy on screen is still right for this month.
    final shown = _serverMonthKey == _monthKey ? _serverMonth : null;
    if (cached?['month'] is Map) {
      _applyMonth(Map<String, dynamic>.from(cached!['month'] as Map));
    } else if (shown != null) {
      _showMonth();
    }
    if (cached?['summary'] is Map) _applySummary(Map<String, dynamic>.from(cached!['summary'] as Map));
    // Cached data is already on screen; the fresh fetch below just replaces it quietly.
    loading.value = cached?['month'] == null && shown == null;
    error.value = '';
    try {
      // Run customer profile refresh in background without stalling month display
      unawaited(refreshCustomer());
      var seen = api.entriesDelivered;
      final results = await Future.wait([
        api.getMilkEntriesForMonth(
          customerId,
          year: selectedYear.value,
          month: selectedMonth.value,
        ),
        loadPayment(),
        loadBillSummary(),
      ]);
      var month = results[0] as Map<String, dynamic>;
      // An entry reached the server during the read: read again, the reply may predate it.
      while (seen != api.entriesDelivered) {
        seen = api.entriesDelivered;
        month = await api.getMilkEntriesForMonth(customerId,
            year: selectedYear.value, month: selectedMonth.value);
      }
      _applyMonth(month);
    } catch (e) {
      error.value = e.toString();
      developer.log('Failed to load month: $e', name: 'MonthlyEntries');
    } finally {
      loading.value = false;
    }
  }

  void _applyMonth(Map<String, dynamic> server) {
    _serverMonth = server;
    _serverMonthKey = _monthKey;
    _showMonth();
  }

  void _showMonth() {
    final data = _withQueued(_serverMonth ?? const {});
    daysInMonth.value = data['daysInMonth'] as int? ?? 30;
    totalLiters.value = _asDouble(data['totalLiters'], 0.0);
    totalAmount.value = _asDouble(data['totalAmount'], 0.0);
    entriesCount.value = data['entriesCount'] as int? ?? 0;
    final entryList = data['entries'] as List? ?? [];
    entries.assignAll(
      entryList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }

  /// Server month plus this customer's entries still in the outbox, so a save shows at once.
  Map<String, dynamic> _withQueued(Map<String, dynamic> data) {
    final prefix = _dateString(selectedYear.value, selectedMonth.value, 1).substring(0, 8);
    var month = data;
    for (final q in api.queuedEntries(customerId: customerId)) {
      final date = '${q['entryDate']}';
      if (date.startsWith(prefix)) {
        month = _withEntry(month, date, (old) => ApiService.mergeEntry(old, q));
      }
    }
    return month;
  }

  /// [data] with the entry on [date] replaced by `next(old)`; totals shift by the change,
  /// so anything else the server counts in them stays.
  static Map<String, dynamic> _withEntry(
      Map<String, dynamic> data, String date, Map Function(Map? old) next) {
    String day(Object? d) => '$d'.length >= 10 ? '$d'.substring(0, 10) : '$d';
    final entries = (data['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final at = entries.indexWhere((e) => day(e['entryDate']) == day(date));
    final old = at < 0 ? null : entries[at];
    final entry = Map<String, dynamic>.from(next(old));
    if (at < 0) {
      entries
        ..add(entry)
        ..sort((a, b) => '${a['entryDate']}'.compareTo('${b['entryDate']}'));
    } else {
      entries[at] = entry;
    }
    double r2(double v) => (v * 100).round() / 100;
    return {
      ...data,
      'entries': entries,
      'entriesCount': entries.length,
      'totalLiters': r2(_asDouble(data['totalLiters'], 0) +
          _asDouble(entry['liters'], 0) - _asDouble(old?['liters'], 0)),
      'totalAmount': r2(_asDouble(data['totalAmount'], 0) +
          _asDouble(entry['total'], 0) - _asDouble(old?['total'], 0)),
    };
  }

  /// Get the entry for a specific day (1-indexed), or null.
  Map<String, dynamic>? entryForDay(int day) {
    final dateStr = _dateString(selectedYear.value, selectedMonth.value, day);
    for (final entry in entries) {
      if ('${entry['entryDate']}' == dateStr) return entry;
    }
    return null;
  }

  /// Build the date string for a given day.
  String _dateString(int year, int month, int day) {
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$year-$m-$d';
  }

  /// Save or update a milk entry for a specific date.
  Future<bool> saveEntry({
    required int day,
    required double liters,
    required double price,
    String? mode,
  }) async {
    if (customerId.isEmpty || saving.value) return false;
    saving.value = true;

    final dateStr = _dateString(selectedYear.value, selectedMonth.value, day);
    final existing = entryForDay(day);

    // Capture undo snapshot before saving
    final snapshot = UndoSnapshot(
      customerId: customerId,
      entryDate: dateStr,
      wasNew: existing == null,
      previousLiters: existing != null ? _asDouble(existing['liters'], 0) : null,
      previousPrice: existing != null ? _asDouble(existing['price'], 0) : null,
      previousTotal: existing != null ? _asDouble(existing['total'], 0) : null,
      entryId: existing?['id']?.toString(),
    );

    try {
      final result = await api.addMilkEntry(
        customerId,
        date: DateTime.utc(
          selectedYear.value,
          selectedMonth.value,
          day,
        ),
        liters: liters,
        price: price,
        mode: mode,
      );

      // Update the entryId in snapshot (for new entries)
      snapshot.entryId = result['id']?.toString();

      // Push onto undo stack
      _pushUndo(snapshot);

      // Refresh data
      await loadMonth();
      saving.value = false;
      return true;
    } catch (e) {
      developer.log('Failed to save entry: $e', name: 'MonthlyEntries');
      saving.value = false;
      return false;
    }
  }

  /// Execute undo of the most recent save.
  Future<bool> undo() async {
    if (undoStack.isEmpty || saving.value) return false;
    saving.value = true;

    final snapshot = undoStack.first;

    try {
      if (snapshot.wasNew && snapshot.entryId != null) {
        // Entry was newly created — delete it
        await api.deleteMilkEntry(customerId, snapshot.entryId!);
      } else if (!snapshot.wasNew &&
          snapshot.previousLiters != null &&
          snapshot.previousPrice != null) {
        // Entry was edited — restore previous values
        final dateParts = snapshot.entryDate.split('-');
        final year = int.parse(dateParts[0]);
        final month = int.parse(dateParts[1]);
        final day = int.parse(dateParts[2]);
        await api.addMilkEntry(
          customerId,
          date: DateTime.utc(year, month, day),
          liters: snapshot.previousLiters!,
          price: snapshot.previousPrice!,
          mode: 'replace',
        );
      }

      undoStack.removeAt(0);
      await loadMonth();
      saving.value = false;
      return true;
    } catch (e) {
      developer.log('Undo failed: $e', name: 'MonthlyEntries');
      saving.value = false;
      return false;
    }
  }

  void _pushUndo(UndoSnapshot snapshot) {
    undoStack.insert(0, snapshot);
    if (undoStack.length > maxUndoHistory) {
      undoStack.removeRange(maxUndoHistory, undoStack.length);
    }
  }

  void clearUndo() => undoStack.clear();

  // ─── Payment Entry Methods ─────────────────────────────────────────────────

  /// Load the payment entry for the current month.
  Future<void> loadPayment() async {
    if (customerId.isEmpty) return;
    try {
      final data = await api.getPaymentEntry(
        customerId: customerId,
        year: selectedYear.value,
        month: selectedMonth.value,
      );
      if (data != null) {
        paymentReceived.value = _asDouble(data['receivedAmount'], 0.0);
        paymentNote.value = '${data['note'] ?? ''}'.trim();
        final dateStr = data['receivedDate'];
        paymentDate.value = dateStr != null ? DateTime.tryParse('$dateStr') : null;
        hasPayment.value = true;
      } else {
        _resetPayment();
      }
    } catch (e) {
      developer.log('Failed to load payment: $e', name: 'MonthlyEntries');
      _resetPayment();
    }
  }

  /// Load past months overdue ledger breakdown and overall net due from backend.
  Future<void> loadBillSummary() async {
    if (customerId.isEmpty) return;
    try {
      final summary = await api.getCustomerBillSummary(
        customerId: customerId,
        year: selectedYear.value,
        month: selectedMonth.value,
      );
      if (summary.isNotEmpty) _applySummary(summary);
    } catch (e) {
      // Never show another month's items on this month's bill
      otherItems.clear();
      developer.log('Failed to load bill summary: $e', name: 'MonthlyEntries');
    }
  }

  void _applySummary(Map<String, dynamic> summary) {
    grossPastDue.value = _asDouble(summary['grossPastDue'], 0.0);
    grossPastAdvance.value = _asDouble(summary['grossPastAdvance'], 0.0);
    pastMonthsDue.value = _asDouble(summary['pastMonthsDue'], 0.0);
    final rawBreakdown = summary['pastMonthsBreakdown'] as List? ?? [];
    pastMonthsBreakdown.assignAll(rawBreakdown.map((e) => '$e').toList());
    netBalanceDue.value = _asDouble(summary['netBalanceDue'], 0.0);
    netAdvance.value = _asDouble(summary['netAdvance'], 0.0);
    otherItems.assignAll(
      (summary['otherItems'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)),
    );

    if (summary.containsKey('thisMonthPaid')) {
      final paid = _asDouble(summary['thisMonthPaid'], 0.0);
      paymentReceived.value = paid;
      hasPayment.value = summary['hasPayment'] == true || paid > 0;
      if (summary['paymentNote'] != null) {
        paymentNote.value = '${summary['paymentNote']}';
      }
      if (summary['paymentDate'] != null) {
        paymentDate.value = DateTime.tryParse('${summary['paymentDate']}');
      }
    }
  }

  /// Save a payment entry for the current month.
  Future<bool> savePayment({
    required double receivedAmount,
    String? note,
    DateTime? receivedDate,
  }) async {
    if (customerId.isEmpty) return false;
    try {
      paymentReceived.value = receivedAmount;
      paymentNote.value = (note ?? '').trim();
      paymentDate.value = receivedDate ?? DateTime.now();
      hasPayment.value = true;

      final curDue = billTotalAmount > receivedAmount
          ? double.parse((billTotalAmount - receivedAmount).toStringAsFixed(2))
          : 0.0;
      final excess = receivedAmount > billTotalAmount
          ? double.parse((receivedAmount - billTotalAmount).toStringAsFixed(2))
          : 0.0;
      final totalCredits = grossPastAdvance.value + excess;
      final remPast = grossPastDue.value > totalCredits
          ? double.parse((grossPastDue.value - totalCredits).toStringAsFixed(2))
          : 0.0;
      pastMonthsDue.value = remPast;
      netBalanceDue.value = double.parse((remPast + curDue).toStringAsFixed(2));
      netAdvance.value = totalCredits > grossPastDue.value
          ? double.parse((totalCredits - grossPastDue.value).toStringAsFixed(2))
          : 0.0;

      await api.savePaymentEntry(
        customerId: customerId,
        year: selectedYear.value,
        month: selectedMonth.value,
        billAmount: billTotalAmount,
        receivedAmount: receivedAmount,
        note: note,
        receivedDate: receivedDate,
      );

      await loadBillSummary();
      return true;
    } catch (e) {
      developer.log('Failed to save payment: $e', name: 'MonthlyEntries');
      await loadBillSummary();
      return false;
    }
  }

  Future<bool> deleteOtherItem(String itemId) async {
    try {
      await api.deleteOtherItem(customerId, itemId);
      otherItems.removeWhere((i) => '${i['id']}' == itemId);
      unawaited(loadBillSummary());
      return true;
    } catch (e) {
      developer.log('Failed to delete other item: $e', name: 'MonthlyEntries');
      return false;
    }
  }

  /// Delete the payment entry for the current month.
  Future<bool> deletePayment() async {
    if (customerId.isEmpty) return false;
    try {
      _resetPayment();
      final remPast = grossPastDue.value > grossPastAdvance.value
          ? double.parse((grossPastDue.value - grossPastAdvance.value).toStringAsFixed(2))
          : 0.0;
      pastMonthsDue.value = remPast;
      netBalanceDue.value = double.parse((remPast + billTotalAmount).toStringAsFixed(2));

      await api.deletePaymentEntry(
        customerId: customerId,
        year: selectedYear.value,
        month: selectedMonth.value,
      );

      await loadBillSummary();
      return true;
    } catch (e) {
      developer.log('Failed to delete payment: $e', name: 'MonthlyEntries');
      await loadBillSummary();
      return false;
    }
  }

  void _resetPayment() {
    paymentReceived.value = 0.0;
    paymentNote.value = '';
    paymentDate.value = null;
    hasPayment.value = false;
  }

  /// Balance due for the current month only.
  double get currentMonthDue {
    final diff = billTotalAmount - paymentReceived.value;
    return diff > 0 ? double.parse(diff.toStringAsFixed(2)) : 0.0;
  }

  /// Outstanding balance for this month (backward compatible).
  double get balanceDue => currentMonthDue;

  /// Overall net total payable across all periods (past overdue + current month due - credits).
  double get netTotalPayable {
    if (netBalanceDue.value > 0) return netBalanceDue.value;
    final past = pastMonthsDue.value;
    final cur = currentMonthDue;
    final adv = grossPastAdvance.value > 0 ? grossPastAdvance.value : netAdvance.value;
    final net = cur + past - adv;
    return net > 0 ? double.parse(net.toStringAsFixed(2)) : 0.0;
  }

  /// Whether all dues for this customer are fully paid.
  bool get isFullyPaid =>
      hasPayment.value && paymentReceived.value >= billTotalAmount && pastMonthsDue.value == 0;

  /// Whether the bill is partially paid.
  bool get isPartiallyPaid =>
      hasPayment.value && paymentReceived.value > 0 && !isFullyPaid;

  /// Whether we're viewing a future month (shouldn't allow entries).
  bool get isFutureMonth {
    final now = DateTime.now();
    return selectedYear.value > now.year ||
        (selectedYear.value == now.year && selectedMonth.value > now.month);
  }

  int get missingDays => daysInMonth.value - entriesCount.value;

  static double _asDouble(dynamic value, double fallback) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? fallback;
  }
}
