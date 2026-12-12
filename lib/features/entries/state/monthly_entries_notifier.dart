import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dairy/core/api/api_provider.dart';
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

double _asDouble(dynamic value, double fallback) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

/// Rounds to paise the way the bill does (via the 2-decimal string).
double _r2(double v) => double.parse(v.toStringAsFixed(2));

String _dateString(int year, int month, int day) {
  final m = month.toString().padLeft(2, '0');
  final d = day.toString().padLeft(2, '0');
  return '$year-$m-$d';
}

const _keep = Object();

/// One customer's month: calendar entries, bill, payment and dues.
@immutable
class MonthlyEntriesState {
  const MonthlyEntriesState({
    required this.customer,
    required this.selectedYear,
    required this.selectedMonth,
    this.dairyName = 'Dairy Desk',
    this.distributorName = '',
    this.distributorPhone = '',
    this.loading = false,
    this.error = '',
    this.entries = const [],
    this.daysInMonth = 30,
    this.totalLiters = 0.0,
    this.totalAmount = 0.0,
    this.entriesCount = 0,
    this.otherItems = const [],
    this.saving = false,
    this.undoStack = const [],
    this.paymentReceived = 0.0,
    this.paymentNote = '',
    this.paymentDate,
    this.hasPayment = false,
    this.grossPastDue = 0.0,
    this.grossPastAdvance = 0.0,
    this.pastMonthsDue = 0.0,
    this.pastMonthsBreakdown = const [],
    this.netBalanceDue = 0.0,
    this.netAdvance = 0.0,
  });

  final Map<String, dynamic> customer;
  final int selectedYear;
  final int selectedMonth;

  // Dairy & distributor profile
  final String dairyName;
  final String distributorName;
  final String distributorPhone;

  final bool loading;
  final String error;
  final List<Map<String, dynamic>> entries;
  final int daysInMonth;
  final double totalLiters;
  final double totalAmount;
  final int entriesCount;

  /// Non-milk purchases (ghee, paneer...) for the month, from the bill summary.
  final List<Map<String, dynamic>> otherItems;

  final bool saving;

  /// Undo history, most recent first.
  final List<UndoSnapshot> undoStack;

  final double paymentReceived;
  final String paymentNote;
  final DateTime? paymentDate;
  final bool hasPayment;

  // Past months ledger & net settlement
  final double grossPastDue;
  final double grossPastAdvance;
  final double pastMonthsDue;
  final List<String> pastMonthsBreakdown;
  final double netBalanceDue;
  final double netAdvance;

  String get customerId => '${customer['id'] ?? customer['cid'] ?? ''}'.trim();
  String get customerName => '${customer['name'] ?? customer['fullName'] ?? ''}';
  String get customerNumber =>
      '${customer['uniqueNumber'] ?? customer['customerNumber'] ?? '—'}';
  String get customerPhone =>
      '${customer['phoneNumber'] ?? customer['phone'] ?? ''}'.trim();
  double get customerDefaultLiters => _asDouble(customer['liters'], 1.0);
  double get customerDefaultPrice => _asDouble(customer['price'], 0.0);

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
    if (totalLiters > 0 && milkBillAmount > 0) {
      return _r2(milkBillAmount / totalLiters);
    }
    return customerDefaultPrice;
  }

  double get otherItemsTotal => _r2(
        otherItems.fold<double>(0, (sum, i) => sum + _asDouble(i['amount'], 0.0)),
      );

  /// Full bill for the month: milk plus other items. Payments and dues use this.
  double get billTotalAmount => _r2(milkBillAmount + otherItemsTotal);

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
          sum += _r2(l * p);
        }
      }
      return _r2(sum);
    }
    return _r2(totalAmount);
  }

  double get averageDailyLiters {
    final active = activeDeliveryDays;
    return active > 0 ? (totalLiters / active) : 0.0;
  }

  /// Get the entry for a specific day (1-indexed), or null.
  Map<String, dynamic>? entryForDay(int day) {
    final dateStr = _dateString(selectedYear, selectedMonth, day);
    for (final entry in entries) {
      if ('${entry['entryDate']}' == dateStr) return entry;
    }
    return null;
  }

  /// Balance due for the current month only.
  double get currentMonthDue {
    final diff = billTotalAmount - paymentReceived;
    return diff > 0 ? _r2(diff) : 0.0;
  }

  /// Outstanding balance for this month (backward compatible).
  double get balanceDue => currentMonthDue;

  /// Overall net total payable across all periods (past overdue + current month due - credits).
  double get netTotalPayable {
    if (netBalanceDue > 0) return netBalanceDue;
    final adv = grossPastAdvance > 0 ? grossPastAdvance : netAdvance;
    final net = currentMonthDue + pastMonthsDue - adv;
    return net > 0 ? _r2(net) : 0.0;
  }

  /// Whether all dues for this customer are fully paid.
  bool get isFullyPaid =>
      hasPayment && paymentReceived >= billTotalAmount && pastMonthsDue == 0;

  /// Whether the bill is partially paid.
  bool get isPartiallyPaid => hasPayment && paymentReceived > 0 && !isFullyPaid;

  /// Whether we're viewing a future month (shouldn't allow entries).
  bool get isFutureMonth {
    final now = DateTime.now();
    return selectedYear > now.year ||
        (selectedYear == now.year && selectedMonth > now.month);
  }

  int get missingDays => daysInMonth - entriesCount;

  MonthlyEntriesState copyWith({
    Map<String, dynamic>? customer,
    int? selectedYear,
    int? selectedMonth,
    String? dairyName,
    String? distributorName,
    String? distributorPhone,
    bool? loading,
    String? error,
    List<Map<String, dynamic>>? entries,
    int? daysInMonth,
    double? totalLiters,
    double? totalAmount,
    int? entriesCount,
    List<Map<String, dynamic>>? otherItems,
    bool? saving,
    List<UndoSnapshot>? undoStack,
    double? paymentReceived,
    String? paymentNote,
    Object? paymentDate = _keep,
    bool? hasPayment,
    double? grossPastDue,
    double? grossPastAdvance,
    double? pastMonthsDue,
    List<String>? pastMonthsBreakdown,
    double? netBalanceDue,
    double? netAdvance,
  }) =>
      MonthlyEntriesState(
        customer: customer ?? this.customer,
        selectedYear: selectedYear ?? this.selectedYear,
        selectedMonth: selectedMonth ?? this.selectedMonth,
        dairyName: dairyName ?? this.dairyName,
        distributorName: distributorName ?? this.distributorName,
        distributorPhone: distributorPhone ?? this.distributorPhone,
        loading: loading ?? this.loading,
        error: error ?? this.error,
        entries: entries ?? this.entries,
        daysInMonth: daysInMonth ?? this.daysInMonth,
        totalLiters: totalLiters ?? this.totalLiters,
        totalAmount: totalAmount ?? this.totalAmount,
        entriesCount: entriesCount ?? this.entriesCount,
        otherItems: otherItems ?? this.otherItems,
        saving: saving ?? this.saving,
        undoStack: undoStack ?? this.undoStack,
        paymentReceived: paymentReceived ?? this.paymentReceived,
        paymentNote: paymentNote ?? this.paymentNote,
        paymentDate: identical(paymentDate, _keep)
            ? this.paymentDate
            : paymentDate as DateTime?,
        hasPayment: hasPayment ?? this.hasPayment,
        grossPastDue: grossPastDue ?? this.grossPastDue,
        grossPastAdvance: grossPastAdvance ?? this.grossPastAdvance,
        pastMonthsDue: pastMonthsDue ?? this.pastMonthsDue,
        pastMonthsBreakdown: pastMonthsBreakdown ?? this.pastMonthsBreakdown,
        netBalanceDue: netBalanceDue ?? this.netBalanceDue,
        netAdvance: netAdvance ?? this.netAdvance,
      );
}

/// One customer's month screen; lives while the screen watches it. The argument is the
/// customer row the screen was opened with (same map instance = same notifier).
final monthlyEntriesProvider = NotifierProvider.autoDispose
    .family<MonthlyEntriesNotifier, MonthlyEntriesState, Map<String, dynamic>>(
  MonthlyEntriesNotifier.new,
);

class MonthlyEntriesNotifier extends Notifier<MonthlyEntriesState> {
  MonthlyEntriesNotifier(this._openedWith);

  final Map<String, dynamic> _openedWith;
  late ApiService api;

  /// Completes when the first load (current month, payment, bill) is done.
  late Future<void> ready;

  static const int maxUndoHistory = 10;

  /// Last month payload from the server (before queued entries are laid over it).
  Map<String, dynamic>? _serverMonth;
  String _serverMonthKey = '';

  static String _keyOf(MonthlyEntriesState s) =>
      '${s.customerId}|${s.selectedYear}|${s.selectedMonth}';

  @override
  MonthlyEntriesState build() {
    api = ref.read(apiProvider);
    api.addPaymentChangeListener(_handleExternalPaymentChange);
    final deliveries = api.deliveredEntries.listen(_onEntryDelivered);
    ref.onDispose(() {
      api.removePaymentChangeListener(_handleExternalPaymentChange);
      deliveries.cancel();
    });
    final now = DateTime.now();
    final initial = MonthlyEntriesState(
      customer: _openedWith,
      selectedYear: now.year,
      selectedMonth: now.month,
    );
    // Loads change the state, which build itself may not: start right after it.
    ready = Future.microtask(() {
      if (!ref.mounted) return null;
      unawaited(loadProfile());
      return loadMonth();
    });
    // Saved copy of this month on the first frame; the server copy replaces it.
    return _withCache(initial);
  }

  /// The server saved an entry for this customer: put its numbers into the month copy
  /// and refresh the bill, which the server calculates.
  void _onEntryDelivered(Map<String, dynamic> saved) {
    final s = state;
    if (saved['customerId'] != s.customerId) return;
    final month = _serverMonth;
    if (month != null && _serverMonthKey == _keyOf(s)) {
      _serverMonth = _withEntry(month, '${saved['entryDate']}',
          (old) => {...?old, 'entryDate': saved['entryDate'], 'liters': saved['liters'], 'price': saved['price'], 'total': saved['total']});
      state = _showMonth(s);
    }
    unawaited(loadBillSummary());
  }

  void _handleExternalPaymentChange(String cid, int y, int m) {
    final s = state;
    if (cid == s.customerId && y == s.selectedYear && m == s.selectedMonth) {
      loadPayment();
      loadBillSummary();
    }
  }

  /// True while the screen is open and still on the month [key] was taken from.
  bool _isCurrent(String key) => ref.mounted && _keyOf(state) == key;

  /// Reload latest customer details (default price/liters) from server.
  Future<void> refreshCustomer() async {
    if (!ref.mounted) return;
    final id = state.customerId;
    if (id.isEmpty) return;
    try {
      final list = await api.getCustomers();
      if (!ref.mounted) return;
      for (final c in list) {
        if ('${c['id']}'.trim() == id) {
          state = state.copyWith(customer: c);
          break;
        }
      }
    } catch (_) {}
  }

  /// Load distributor / dairy profile if session is present.
  Future<void> loadProfile() async {
    if (!api.hasSession) return;
    try {
      final p = await api.getProfile();
      if (!ref.mounted) return;
      String? text(Object? v) => v != null && '$v'.trim().isNotEmpty ? '$v' : null;
      state = state.copyWith(
        dairyName: text(p['dairyName']),
        distributorName: text(p['name']),
        distributorPhone: text(p['phoneNumber']),
      );
    } catch (_) {
      // Graceful fallback to default values
    }
  }

  /// Navigate to the previous month.
  void previousMonth() {
    final s = state;
    s.selectedMonth == 1
        ? setMonthYear(s.selectedYear - 1, 12)
        : setMonthYear(s.selectedYear, s.selectedMonth - 1);
  }

  /// Navigate to the next month.
  void nextMonth() {
    final s = state;
    s.selectedMonth == 12
        ? setMonthYear(s.selectedYear + 1, 1)
        : setMonthYear(s.selectedYear, s.selectedMonth + 1);
  }

  /// Set month/year directly.
  void setMonthYear(int year, int month) {
    state = state.copyWith(selectedYear: year, selectedMonth: month);
    loadMonth();
  }

  /// Load entries for the selected month.
  Future<void> loadMonth() async {
    if (!ref.mounted) return;
    var s = state;
    if (s.customerId.isEmpty) return;
    final key = _keyOf(s);
    final cached = api.cachedMonth(s.customerId, s.selectedYear, s.selectedMonth);
    // The cache is dropped when an entry is sent; the copy on screen is still right for this month.
    final shown = _serverMonthKey == key ? _serverMonth : null;
    if (cached?['month'] is Map) {
      s = _withMonth(s, Map<String, dynamic>.from(cached!['month'] as Map));
    } else if (shown != null) {
      s = _showMonth(s);
    }
    if (cached?['summary'] is Map) {
      s = _withSummary(s, Map<String, dynamic>.from(cached!['summary'] as Map));
    }
    // Cached data is already on screen; the fresh fetch below just replaces it quietly.
    state = s.copyWith(loading: cached?['month'] == null && shown == null, error: '');
    final id = s.customerId, year = s.selectedYear, month = s.selectedMonth;
    try {
      // Run customer profile refresh in background without stalling month display
      unawaited(refreshCustomer());
      var seen = api.entriesDelivered;
      final results = await Future.wait([
        api.getMilkEntriesForMonth(id, year: year, month: month),
        loadPayment(),
        loadBillSummary(),
      ]);
      var data = results[0] as Map<String, dynamic>;
      // An entry reached the server during the read: read again, the reply may predate it.
      while (seen != api.entriesDelivered) {
        seen = api.entriesDelivered;
        data = await api.getMilkEntriesForMonth(id, year: year, month: month);
      }
      // A reply for a month the user already left is dropped.
      if (_isCurrent(key)) state = _withMonth(state, data);
    } catch (e) {
      if (_isCurrent(key)) state = state.copyWith(error: e.toString());
      developer.log('Failed to load month: $e', name: 'MonthlyEntries');
    } finally {
      if (_isCurrent(key)) state = state.copyWith(loading: false);
    }
  }

  MonthlyEntriesState _withCache(MonthlyEntriesState s) {
    if (s.customerId.isEmpty) return s;
    final cached = api.cachedMonth(s.customerId, s.selectedYear, s.selectedMonth);
    if (cached?['month'] is Map) {
      s = _withMonth(s, Map<String, dynamic>.from(cached!['month'] as Map));
    }
    if (cached?['summary'] is Map) {
      s = _withSummary(s, Map<String, dynamic>.from(cached!['summary'] as Map));
    }
    return s;
  }

  MonthlyEntriesState _withMonth(MonthlyEntriesState s, Map<String, dynamic> server) {
    _serverMonth = server;
    _serverMonthKey = _keyOf(s);
    return _showMonth(s);
  }

  MonthlyEntriesState _showMonth(MonthlyEntriesState s) {
    final data = _withQueued(s, _serverMonth ?? const {});
    final entryList = data['entries'] as List? ?? [];
    return s.copyWith(
      daysInMonth: data['daysInMonth'] as int? ?? 30,
      totalLiters: _asDouble(data['totalLiters'], 0.0),
      totalAmount: _asDouble(data['totalAmount'], 0.0),
      entriesCount: data['entriesCount'] as int? ?? 0,
      entries: entryList
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );
  }

  /// Server month plus this customer's entries still in the outbox, so a save shows at once.
  Map<String, dynamic> _withQueued(MonthlyEntriesState s, Map<String, dynamic> data) {
    final prefix = _dateString(s.selectedYear, s.selectedMonth, 1).substring(0, 8);
    var month = data;
    for (final q in api.queuedEntries(customerId: s.customerId)) {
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

  /// Save or update a milk entry for a specific date.
  Future<bool> saveEntry({
    required int day,
    required double liters,
    required double price,
    String? mode,
  }) async {
    final s = state;
    if (s.customerId.isEmpty || s.saving) return false;
    state = s.copyWith(saving: true);

    final existing = s.entryForDay(day);

    // Capture undo snapshot before saving
    final snapshot = UndoSnapshot(
      customerId: s.customerId,
      entryDate: _dateString(s.selectedYear, s.selectedMonth, day),
      wasNew: existing == null,
      previousLiters: existing != null ? _asDouble(existing['liters'], 0) : null,
      previousPrice: existing != null ? _asDouble(existing['price'], 0) : null,
      previousTotal: existing != null ? _asDouble(existing['total'], 0) : null,
      entryId: existing?['id']?.toString(),
    );

    try {
      final result = await api.addMilkEntry(
        s.customerId,
        date: DateTime.utc(s.selectedYear, s.selectedMonth, day),
        liters: liters,
        price: price,
        mode: mode,
      );

      // Update the entryId in snapshot (for new entries)
      snapshot.entryId = result['id']?.toString();
      if (!ref.mounted) return true;
      _pushUndo(snapshot);

      // Refresh data
      await loadMonth();
      if (ref.mounted) state = state.copyWith(saving: false);
      return true;
    } catch (e) {
      developer.log('Failed to save entry: $e', name: 'MonthlyEntries');
      if (ref.mounted) state = state.copyWith(saving: false);
      return false;
    }
  }

  /// Execute undo of the most recent save.
  Future<bool> undo() async {
    final s = state;
    if (s.undoStack.isEmpty || s.saving) return false;
    state = s.copyWith(saving: true);

    final snapshot = s.undoStack.first;

    try {
      if (snapshot.wasNew && snapshot.entryId != null) {
        // Entry was newly created — delete it
        await api.deleteMilkEntry(s.customerId, snapshot.entryId!);
      } else if (!snapshot.wasNew &&
          snapshot.previousLiters != null &&
          snapshot.previousPrice != null) {
        // Entry was edited — restore previous values
        final dateParts = snapshot.entryDate.split('-');
        await api.addMilkEntry(
          s.customerId,
          date: DateTime.utc(
            int.parse(dateParts[0]),
            int.parse(dateParts[1]),
            int.parse(dateParts[2]),
          ),
          liters: snapshot.previousLiters!,
          price: snapshot.previousPrice!,
          mode: 'replace',
        );
      }
      if (!ref.mounted) return true;

      state = state.copyWith(undoStack: state.undoStack.skip(1).toList());
      await loadMonth();
      if (ref.mounted) state = state.copyWith(saving: false);
      return true;
    } catch (e) {
      developer.log('Undo failed: $e', name: 'MonthlyEntries');
      if (ref.mounted) state = state.copyWith(saving: false);
      return false;
    }
  }

  void _pushUndo(UndoSnapshot snapshot) {
    state = state.copyWith(
      undoStack: [snapshot, ...state.undoStack].take(maxUndoHistory).toList(),
    );
  }

  void clearUndo() => state = state.copyWith(undoStack: const []);

  // ─── Payment Entry Methods ─────────────────────────────────────────────────

  /// Load the payment entry for the current month.
  Future<void> loadPayment() async {
    if (!ref.mounted) return;
    final s = state;
    if (s.customerId.isEmpty) return;
    final key = _keyOf(s);
    try {
      final data = await api.getPaymentEntry(
        customerId: s.customerId,
        year: s.selectedYear,
        month: s.selectedMonth,
      );
      if (!_isCurrent(key)) return;
      if (data != null) {
        final dateStr = data['receivedDate'];
        state = state.copyWith(
          paymentReceived: _asDouble(data['receivedAmount'], 0.0),
          paymentNote: '${data['note'] ?? ''}'.trim(),
          paymentDate: dateStr != null ? DateTime.tryParse('$dateStr') : null,
          hasPayment: true,
        );
      } else {
        state = _withoutPayment(state);
      }
    } catch (e) {
      developer.log('Failed to load payment: $e', name: 'MonthlyEntries');
      if (_isCurrent(key)) state = _withoutPayment(state);
    }
  }

  /// Load past months overdue ledger breakdown and overall net due from backend.
  Future<void> loadBillSummary() async {
    if (!ref.mounted) return;
    final s = state;
    if (s.customerId.isEmpty) return;
    final key = _keyOf(s);
    try {
      final summary = await api.getCustomerBillSummary(
        customerId: s.customerId,
        year: s.selectedYear,
        month: s.selectedMonth,
      );
      if (_isCurrent(key) && summary.isNotEmpty) state = _withSummary(state, summary);
    } catch (e) {
      // Never show another month's items on this month's bill
      if (_isCurrent(key)) state = state.copyWith(otherItems: const []);
      developer.log('Failed to load bill summary: $e', name: 'MonthlyEntries');
    }
  }

  static MonthlyEntriesState _withSummary(
      MonthlyEntriesState s, Map<String, dynamic> summary) {
    s = s.copyWith(
      grossPastDue: _asDouble(summary['grossPastDue'], 0.0),
      grossPastAdvance: _asDouble(summary['grossPastAdvance'], 0.0),
      pastMonthsDue: _asDouble(summary['pastMonthsDue'], 0.0),
      pastMonthsBreakdown: [
        for (final e in summary['pastMonthsBreakdown'] as List? ?? []) '$e',
      ],
      netBalanceDue: _asDouble(summary['netBalanceDue'], 0.0),
      netAdvance: _asDouble(summary['netAdvance'], 0.0),
      otherItems: (summary['otherItems'] as List? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
    );

    if (summary.containsKey('thisMonthPaid')) {
      final paid = _asDouble(summary['thisMonthPaid'], 0.0);
      s = s.copyWith(
        paymentReceived: paid,
        hasPayment: summary['hasPayment'] == true || paid > 0,
        paymentNote: summary['paymentNote'] != null ? '${summary['paymentNote']}' : null,
        paymentDate: summary['paymentDate'] != null
            ? DateTime.tryParse('${summary['paymentDate']}')
            : _keep,
      );
    }
    return s;
  }

  /// Save a payment entry for the current month.
  Future<bool> savePayment({
    required double receivedAmount,
    String? note,
    DateTime? receivedDate,
  }) async {
    final s0 = state;
    if (s0.customerId.isEmpty) return false;
    try {
      final s = s0.copyWith(
        paymentReceived: receivedAmount,
        paymentNote: (note ?? '').trim(),
        paymentDate: receivedDate ?? DateTime.now(),
        hasPayment: true,
      );
      final bill = s.billTotalAmount;
      final curDue = bill > receivedAmount ? _r2(bill - receivedAmount) : 0.0;
      final excess = receivedAmount > bill ? _r2(receivedAmount - bill) : 0.0;
      final totalCredits = s.grossPastAdvance + excess;
      final remPast = s.grossPastDue > totalCredits ? _r2(s.grossPastDue - totalCredits) : 0.0;
      state = s.copyWith(
        pastMonthsDue: remPast,
        netBalanceDue: _r2(remPast + curDue),
        netAdvance: totalCredits > s.grossPastDue ? _r2(totalCredits - s.grossPastDue) : 0.0,
      );

      await api.savePaymentEntry(
        customerId: s.customerId,
        year: s.selectedYear,
        month: s.selectedMonth,
        billAmount: bill,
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
      await api.deleteOtherItem(state.customerId, itemId);
      if (!ref.mounted) return true;
      state = state.copyWith(otherItems: [
        for (final i in state.otherItems)
          if ('${i['id']}' != itemId) i,
      ]);
      unawaited(loadBillSummary());
      return true;
    } catch (e) {
      developer.log('Failed to delete other item: $e', name: 'MonthlyEntries');
      return false;
    }
  }

  /// Delete the payment entry for the current month.
  Future<bool> deletePayment() async {
    final s0 = state;
    if (s0.customerId.isEmpty) return false;
    try {
      final s = _withoutPayment(s0);
      final remPast = s.grossPastDue > s.grossPastAdvance
          ? _r2(s.grossPastDue - s.grossPastAdvance)
          : 0.0;
      state = s.copyWith(
        pastMonthsDue: remPast,
        netBalanceDue: _r2(remPast + s.billTotalAmount),
      );

      await api.deletePaymentEntry(
        customerId: s.customerId,
        year: s.selectedYear,
        month: s.selectedMonth,
      );

      await loadBillSummary();
      return true;
    } catch (e) {
      developer.log('Failed to delete payment: $e', name: 'MonthlyEntries');
      await loadBillSummary();
      return false;
    }
  }

  static MonthlyEntriesState _withoutPayment(MonthlyEntriesState s) => s.copyWith(
        paymentReceived: 0.0,
        paymentNote: '',
        paymentDate: null,
        hasPayment: false,
      );
}
