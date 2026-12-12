import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/milk_card/milk_card_pdf.dart';
import 'package:dairy/features/milk_card/milk_card_share.dart';
import 'package:dairy/features/messages/whatsapp_fail_reason.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/features/plans/widgets/plan_widgets.dart';
import 'package:dairy/core/services/whatsapp_app.dart';

enum BillType { daily, weekly, biweekly, monthly }

double _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
double _money(double v) => (v * 100).roundToDouble() / 100;
DateTime? _dayOf(Object? v) {
  final d = DateTime.tryParse('$v');
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// Liters as the WhatsApp templates print them: "2.5", "30", "61.25".
String billQty(double v) {
  final r = (v * 100).round() / 100;
  return r == r.truncateToDouble() ? '${r.toInt()}' : '$r';
}

String billDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

/// Bill numbers for one period, from the server's milk entries and ledger summary.
class BillFigures {
  const BillFigures({
    required this.from,
    required this.to,
    required this.liters,
    required this.milkAmount,
    required this.otherAmount,
    required this.rate,
    required this.days,
    required this.hasEntries,
    required this.previousDue,
    required this.advance,
    required this.paid,
    required this.totalDue,
    required this.advanceLeft,
    required this.matchesLedger,
    this.perDay = const [],
  });

  final DateTime from;
  final DateTime to;
  final double liters;
  final double milkAmount;
  final double otherAmount;
  final double rate;
  final int days;
  final bool hasEntries;

  /// Ledger for the summary's month: opening due/advance, this month's payment, closing balance.
  final double previousDue;
  final double advance;
  final double paid;
  final double totalDue;
  final double advanceLeft;

  /// False when the entries and the ledger disagree (stale data); nothing is sent then.
  final bool matchesLedger;

  /// Days of the period with an entry or item, in order: (day, liters, milk + items amount).
  final List<(DateTime, double, double)> perDay;

  double get amount => _money(milkAmount + otherAmount);
}

/// [day] is today for daily/weekly/bi-weekly bills and any day of the month for monthly.
/// [entries] are that month's milk entries and [summary] its bill summary.
BillFigures billFigures(BillType type, DateTime day, List<Map> entries, Map summary) {
  final lastDay = DateTime(day.year, day.month + 1, 0).day;
  final (fromDay, toDay) = switch (type) {
    BillType.daily => (day.day, day.day),
    BillType.weekly => (math.max(1, day.day - 6), day.day),
    BillType.biweekly => (math.max(1, day.day - 14), day.day),
    BillType.monthly => (1, lastDay),
  };
  bool inMonth(DateTime? d) => d != null && d.year == day.year && d.month == day.month;
  bool inRange(DateTime? d) => inMonth(d) && d!.day >= fromDay && d.day <= toDay;

  var liters = 0.0, milk = 0.0, monthMilk = 0.0, days = 0, any = false;
  final prices = <double>{};
  final byDay = <int, (double, double)>{};
  void addDay(int d, double l, double amt) {
    final (pl, pa) = byDay[d] ?? (0.0, 0.0);
    byDay[d] = (pl + l, pa + amt);
  }

  for (final e in entries) {
    final d = _dayOf(e['entryDate']);
    final l = _num(e['liters']);
    final total = e['total'] != null ? _num(e['total']) : _money(l * _num(e['price']));
    if (inMonth(d)) monthMilk += total;
    if (!inRange(d)) continue;
    any = true;
    liters += l;
    milk += total;
    addDay(d!.day, l, total);
    if (l > 0) {
      days++;
      prices.add(_num(e['price']));
    }
  }
  var other = 0.0, monthOther = 0.0;
  for (final i in (summary['otherItems'] as List? ?? const []).whereType<Map>()) {
    final d = _dayOf(i['entryDate']);
    if (inMonth(d)) monthOther += _num(i['amount']);
    if (inRange(d)) {
      any = true;
      other += _num(i['amount']);
      addDay(d!.day, 0, _num(i['amount']));
    }
  }
  liters = _money(liters);
  milk = _money(milk);

  final previousDue = _num(summary['grossPastDue']);
  final advance = _num(summary['grossPastAdvance']);
  final paid = _num(summary['thisMonthPaid']);
  final monthBill = _money(monthMilk + monthOther);
  // The ledger rolls opening balance + this month - payment into exactly one of due/advance.
  final closing = _money(previousDue - advance + monthBill - paid);
  final totalDue = _num(summary['netBalanceDue']);
  final advanceLeft = _num(summary['netAdvance']);
  final matches = (monthBill - _num(summary['thisMonthBill'])).abs() < 0.01 &&
      (closing - (totalDue - advanceLeft)).abs() < 0.01;

  return BillFigures(
    from: DateTime(day.year, day.month, fromDay),
    to: DateTime(day.year, day.month, toDay),
    liters: liters,
    milkAmount: milk,
    otherAmount: _money(other),
    // One price all period -> that price; mixed prices -> the true average.
    rate: prices.length == 1
        ? prices.first
        : liters > 0
            ? _money(milk / liters)
            : _num(summary['defaultPrice']),
    days: days,
    hasEntries: any,
    previousDue: previousDue,
    advance: advance,
    paid: paid,
    totalDue: totalDue,
    advanceLeft: advanceLeft,
    matchesLedger: matches,
    perDay: [
      for (final d in byDay.keys.toList()..sort())
        (DateTime(day.year, day.month, d), _money(byDay[d]!.$1), _money(byDay[d]!.$2)),
    ],
  );
}

/// Day label inside weekly / bi-weekly bills, e.g. "01-12".
String billDayLabel(DateTime d) => '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}';

/// {{4}} of the weekly / bi-weekly templates: every day joined with " | ", then the period
/// total and balance due. Must match bill-templates.ts on the server.
String billDaysLine(BillFigures f, String lang) {
  final w = _words[lang] ?? _words['en']!;
  String rs(double v) => '₹${v.toStringAsFixed(2)}';
  return [
    for (final (d, l, amt) in f.perDay)
      l == 0 && amt == 0 ? '${billDayLabel(d)} -' : '${billDayLabel(d)} ${billQty(l)} ${w['l']} ${rs(amt)}',
    '${w['total']} ${billQty(f.liters)} ${w['l']} ${rs(f.amount)} · ${w['due']} ${rs(f.totalDue)}',
  ].join(' | ');
}

// Message text per language. Mirrors the milk_* WhatsApp templates line for line (header in
// bold, footer last), so "Open in WhatsApp" and the preview say exactly what the API sends.
const _words = <String, Map<String, String>>{
  'en': {
    'daily': 'Daily Milk Bill', 'weekly': 'Weekly Milk Bill', 'biweekly': 'Bi-Weekly Milk Bill',
    'monthly': 'Monthly Milk Bill', 'hello': 'Hello', 'date': 'Date', 'milk': 'Milk', 'rate': 'Rate',
    'perL': 'per litre', 'amount': 'Amount', 'dairy': 'Dairy', 'distributor': 'Distributor',
    'period': 'Period', 'to': 'to', 'customer': 'Customer', 'month': 'Month', 'totalMilk': 'Total Milk',
    'slashL': '/L', 'prevDue': 'Previous Due', 'totalDue': 'Total Due', 'l': 'L',
    'total': 'Total', 'due': 'Due', 'truck': '🚚 ', 'dailyFooter': 'This is your official milk bill.',
    'monthlyFooter': 'This is your official monthly milk bill.',
  },
  'hi': {
    'daily': 'दैनिक दूध बिल', 'weekly': 'साप्ताहिक दूध बिल', 'biweekly': 'पाक्षिक दूध बिल',
    'monthly': 'मासिक दूध बिल', 'hello': 'नमस्ते', 'date': 'तारीख', 'milk': 'दूध', 'rate': 'भाव',
    'perL': 'प्रति लीटर', 'amount': 'राशि', 'dairy': 'डेयरी', 'distributor': 'वितरक',
    'period': 'अवधि', 'to': 'से', 'customer': 'ग्राहक', 'month': 'महीना', 'totalMilk': 'कुल दूध',
    'slashL': '/लीटर', 'prevDue': 'पिछला बकाया', 'totalDue': 'कुल बकाया', 'l': 'लीटर',
    'total': 'कुल', 'due': 'बकाया', 'truck': '', 'dailyFooter': 'यह आपका आधिकारिक दूध बिल है।',
    'monthlyFooter': 'यह आपका आधिकारिक मासिक दूध बिल है।',
  },
  'gu': {
    'daily': 'દૈનિક દૂધ બિલ', 'weekly': 'સાપ્તાહિક દૂધ બિલ', 'biweekly': 'પખવાડિક દૂધ બિલ',
    'monthly': 'માસિક દૂધ બિલ', 'hello': 'નમસ્તે', 'date': 'તારીખ', 'milk': 'દૂધ', 'rate': 'ભાવ',
    'perL': 'પ્રતિ લિટર', 'amount': 'રકમ', 'dairy': 'ડેરી', 'distributor': 'વિતરક',
    'period': 'સમયગાળો', 'to': 'થી', 'customer': 'ગ્રાહક', 'month': 'મહિનો', 'totalMilk': 'કુલ દૂધ',
    'slashL': '/લિટર', 'prevDue': 'અગાઉની બાકી', 'totalDue': 'કુલ બાકી', 'l': 'લિટર',
    'total': 'કુલ', 'due': 'બાકી', 'truck': '🚚 ', 'dailyFooter': 'આ તમારું સત્તાવાર દૂધ બિલ છે.',
    'monthlyFooter': 'આ તમારું સત્તાવાર માસિક દૂધ બિલ છે.',
  },
};

/// The bill message in [lang], as the matching WhatsApp template renders it.
String billMessage(
  BillType type,
  BillFigures f, {
  required String lang,
  required String customer,
  required String monthLabel,
  required String dairy,
  required String owner,
  required String phone,
}) {
  final w = _words[lang] ?? _words['en']!;
  final qty = '${billQty(f.liters)} ${w['l']}';
  String rs(double v) => '₹${v.toStringAsFixed(2)}';
  // The Hindi templates have no 🚚 on the distributor line.
  final contact = '🏪 ${w['dairy']}: $dairy\n'
      '${w['truck']}${w['distributor']}: $owner${phone.isEmpty ? '' : ' ($phone)'}';
  switch (type) {
    case BillType.daily:
      return '*${w['daily']}*\n${w['hello']} $customer,\n📅 ${w['date']}: ${billDate(f.from)}\n\n'
          '🥛 ${w['milk']}: $qty\n💰 ${w['rate']}: ${rs(f.rate)} ${w['perL']}\n🧾 ${w['amount']}: ${rs(f.amount)}\n\n'
          '$contact\n\n_${w['dailyFooter']}_';
    case BillType.weekly:
    case BillType.biweekly:
      return '*${w[type.name]}*\n${w['hello']} $customer,\n'
          '📆 ${w['period']}: ${billDate(f.from)} ${w['to']} ${billDate(f.to)}\n\n🥛 ${billDaysLine(f, lang)}\n\n$contact';
    case BillType.monthly:
      return '*${w['monthly']}*\n👤 ${w['customer']}: $customer\n🗓️ ${w['month']}: $monthLabel\n\n'
          '🥛 ${w['totalMilk']}: $qty\n💰 ${w['rate']}: ${rs(f.rate)}${w['slashL']}\n'
          '🧾 ${w['amount']}: ${rs(f.amount)}\n📌 ${w['prevDue']}: ${rs(f.previousDue - f.advance)}\n'
          '✅ ${w['totalDue']}: ${rs(f.totalDue)}\n\n$contact\n\n_${w['monthlyFooter']}_';
  }
}

const _wa = Color(0xff075e54);
const _waLight = Color(0xff25D366);
const _ink = Color(0xff1f2937);
const _muted = Color(0xff64748b);
const _line = Color(0xffe2e8f0);
const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// "December 2026" in the app language.
String billMonthLabel(DateTime d) => '${T.t(_monthNames[d.month - 1])} ${d.year}';

const billTypeIcons = {
  BillType.daily: LucideIcons.sunMedium,
  BillType.weekly: LucideIcons.calendarDays,
  BillType.biweekly: LucideIcons.calendarRange,
  BillType.monthly: LucideIcons.receiptText,
};
const billTypeLabels = {
  BillType.daily: 'Daily',
  BillType.weekly: 'Weekly',
  BillType.biweekly: 'Bi-weekly',
  BillType.monthly: 'Monthly',
};

/// Body of POST /whatsapp/send-bill for one customer's bill.
/// [monthToDate] is the bill month's total so far (summary 'thisMonthBill').
Map<String, dynamic> billRequest(
  BillType type,
  BillFigures f, {
  required String phone,
  required String customerName,
  required String lang,
  required String monthLabel,
  required double monthToDate,
}) {
  final monthly = type == BillType.monthly;
  return {
    'to': phone,
    'customerName': customerName,
    'type': type.name,
    'language': lang,
    'date': billDate(f.from),
    'periodFrom': billDate(f.from),
    'periodTo': billDate(f.to),
    'days': [
      for (final (d, l, amt) in f.perDay) {'date': billDayLabel(d), 'liters': l, 'amount': amt},
    ],
    'monthName': monthLabel,
    'totalDays': f.days,
    'liters': f.liters,
    'totalLiters': f.liters,
    'ratePerLiter': f.rate,
    'totalAmount': f.amount,
    'monthlyAmount': f.amount,
    'monthToDateBill': monthToDate,
    // Monthly: opening due (advance and payment go separately). Daily fallback template
    // shows month-to-date + previous due, so previous due there is the rest of the balance.
    'previousDue': monthly ? f.previousDue : _money(f.totalDue - monthToDate),
    'advanceCredit': f.advance,
    'paidAmount': f.paid,
    'netPayable': f.totalDue,
  };
}

/// WhatsApp number with country code (10 digits -> 91...), or '' when not a valid mobile.
String billPhone(Object? raw) {
  final d = '${raw ?? ''}'.replaceAll(RegExp(r'\D'), '');
  final p = d.length == 10 ? '91$d' : d;
  final ok = RegExp(r'^91[6-9]\d{9}$').hasMatch(p) || (!p.startsWith('91') && p.length >= 11 && p.length <= 15);
  return ok ? p : '';
}

class SendWhatsAppBillSheet extends StatefulWidget {
  const SendWhatsAppBillSheet({
    super.key,
    required this.api,
    required this.customer,
    this.initialBillType = BillType.daily,
    this.year,
    this.month,
  });

  final ApiService api;
  final Map<String, dynamic> customer;
  final BillType initialBillType;

  /// Month of the monthly bill; the current month when null.
  final int? year;
  final int? month;

  static Future<void> show(
    BuildContext context, {
    required ApiService api,
    required Map<String, dynamic> customer,
    BillType initialBillType = BillType.daily,
    int? year,
    int? month,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => SendWhatsAppBillSheet(
        api: api,
        customer: customer,
        initialBillType: initialBillType,
        year: year,
        month: month,
      ),
    );
  }

  @override
  State<SendWhatsAppBillSheet> createState() => _SendWhatsAppBillSheetState();
}

class _SendWhatsAppBillSheetState extends State<SendWhatsAppBillSheet> {
  late final List<String> _apiKinds = apiBillKinds();
  late final List<BillType> _types = _apiKinds.isEmpty
      ? const [BillType.monthly]
      : [for (final k in _apiKinds) BillType.values.byName(k)];
  bool get _apiAllowed => _apiKinds.isNotEmpty;

  late BillType _type =
      _types.contains(widget.initialBillType) ? widget.initialBillType : _types.first;

  final _today = DateTime.now();
  late final DateTime _billMonth = DateTime(widget.year ?? _today.year, widget.month ?? _today.month);
  bool get _monthIsCurrent => _billMonth.year == _today.year && _billMonth.month == _today.month;

  bool _loading = true;
  bool _sending = false;
  bool _sendingPdf = false;
  String? _loadError;
  String? _error;
  String? _success;

  // Current month (daily, weekly, bi-weekly) and the bill month (monthly); the same when equal.
  Map<String, dynamic> _curSummary = {};
  List<Map> _curEntries = [];
  Map<String, dynamic> _monthSummary = {};
  List<Map> _monthEntries = [];
  Map<String, dynamic> _profile = {};

  String get _lang =>
      Get.isRegistered<AppLanguageController>() ? Get.find<AppLanguageController>().language.value : 'en';
  String get _customerId => '${widget.customer['id'] ?? widget.customer['cid'] ?? ''}'.trim();
  String get _customerName => '${widget.customer['name'] ?? widget.customer['fullName'] ?? ''}'.trim();
  String get _customerNumber => '${widget.customer['uniqueNumber'] ?? widget.customer['customerNumber'] ?? ''}';
  String get _monthLabel => billMonthLabel(_billMonth);

  String get _phone {
    final d = '${widget.customer['phoneNumber'] ?? widget.customer['phone'] ?? ''}'.replaceAll(RegExp(r'\D'), '');
    return d.length == 10 ? '91$d' : d;
  }

  bool get _hasValidPhone => RegExp(r'^91[6-9]\d{9}$').hasMatch(_phone) ||
      (!_phone.startsWith('91') && _phone.length >= 11 && _phone.length <= 15);

  String get _dairyName {
    final p = '${_profile['dairyName'] ?? ''}'.trim();
    if (p.isNotEmpty) return p;
    return Get.isRegistered<DashboardController>() ? Get.find<DashboardController>().dairyName.value.trim() : '';
  }

  String get _ownerName {
    final p = '${_profile['name'] ?? ''}'.trim();
    if (p.isNotEmpty) return p;
    return Get.isRegistered<DashboardController>() ? Get.find<DashboardController>().ownerName.value.trim() : '';
  }

  String get _ownerPhone => '${_profile['phoneNumber'] ?? ''}'.trim();

  BillFigures get _figures => _type == BillType.monthly
      ? billFigures(_type, _billMonth, _monthEntries, _monthSummary)
      : billFigures(_type, _today, _curEntries, _curSummary);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    List<Map> entriesOf(Map<String, dynamic> m) => (m['entries'] as List? ?? const []).whereType<Map>().toList();
    try {
      final id = _customerId;
      final r = await Future.wait<Map<String, dynamic>>([
        widget.api.getCustomerBillSummary(customerId: id, year: _today.year, month: _today.month),
        widget.api.getMilkEntriesForMonth(id, year: _today.year, month: _today.month),
        if (!_monthIsCurrent) ...[
          widget.api.getCustomerBillSummary(customerId: id, year: _billMonth.year, month: _billMonth.month),
          widget.api.getMilkEntriesForMonth(id, year: _billMonth.year, month: _billMonth.month),
        ],
        widget.api.getProfile().catchError((_) => <String, dynamic>{}),
      ]);
      if (r[0].isEmpty || (!_monthIsCurrent && r[2].isEmpty)) throw Exception('empty summary');
      if (!mounted) return;
      setState(() {
        _curSummary = r[0];
        _curEntries = entriesOf(r[1]);
        _monthSummary = _monthIsCurrent ? r[0] : r[2];
        _monthEntries = _monthIsCurrent ? _curEntries : entriesOf(r[3]);
        _profile = r.last;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = T.t('Could not load bill details. Check your internet and try again.');
      });
    }
  }

  String _message(BillFigures f) => billMessage(
        _type,
        f,
        lang: _lang,
        customer: _customerName,
        monthLabel: _monthLabel,
        dairy: _dairyName.isEmpty ? _ownerName : _dairyName,
        owner: _ownerName.isEmpty ? _dairyName : _ownerName,
        phone: _ownerPhone,
      );

  /// Why this bill cannot go out right now, or null.
  String? _blockReason(BillFigures f) {
    if (!_hasValidPhone) return T.t('Add a mobile number from Edit customer to send this message.');
    if (!f.matchesLedger) return T.t('Bill figures are out of date. Tap retry to reload them.');
    if (_type == BillType.daily && !f.hasEntries) return T.t('No milk entry for today yet.');
    return null;
  }

  Future<void> _sendViaApi() async {
    final f = _figures;
    if (_blockReason(f) != null) return;
    setState(() {
      _sending = true;
      _error = null;
      _success = null;
    });
    try {
      final res = await widget.api.sendWhatsAppBill(billRequest(
        _type,
        f,
        phone: _phone,
        customerName: _customerName,
        lang: _lang,
        monthLabel: _monthLabel,
        monthToDate: _num(_curSummary['thisMonthBill']),
      ));
      if (res['messageId'] == null) throw Exception(res['message'] ?? T.t('WhatsApp did not accept the message.'));
      if (!mounted) return;
      // Close the sheet and confirm on the screen underneath for 2 seconds.
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.check_circle, color: Colors.white),
          const SizedBox(width: 10),
          Expanded(child: Text(T.t('Bill sent on WhatsApp.'))),
        ]),
        backgroundColor: const Color(0xff2d7a55),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
      return;
    } catch (e) {
      if (mounted) setState(() => _error = '${T.t('Bill not sent.')} ${whatsAppFailReason(e)}');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openWhatsApp() async {
    final f = _figures;
    if (_blockReason(f) != null) return;
    try {
      await openWhatsAppChat(context, _phone, _message(f));
    } catch (e) {
      if (mounted) setState(() => _error = '${T.t('Could not open WhatsApp')}: $e');
    }
  }

  Future<void> _sendPdf() async {
    final f = _figures;
    if (_blockReason(f) != null) return;
    final liters = <int, double>{};
    final amounts = <int, double>{};
    for (final e in _monthEntries) {
      final d = _dayOf(e['entryDate']);
      if (d == null || d.year != _billMonth.year || d.month != _billMonth.month) continue;
      final l = _num(e['liters']);
      liters[d.day] = l;
      amounts[d.day] = e['total'] != null ? _num(e['total']) : _money(l * _num(e['price']));
    }
    setState(() => _sendingPdf = true);
    try {
      await sendMilkCardToWhatsApp(
        MilkCardData(
          dairyName: _dairyName.isEmpty ? _ownerName : _dairyName,
          dairyPhone: _ownerPhone,
          customerName: _customerName,
          customerNumber: _customerNumber,
          monthLabel: _monthLabel,
          daysInMonth: DateTime(_billMonth.year, _billMonth.month + 1, 0).day,
          litersByDay: liters,
          amountByDay: amounts,
          rate: f.rate,
          milkAmount: f.milkAmount,
          otherItems: [
            for (final i in (_monthSummary['otherItems'] as List? ?? const []).whereType<Map>())
              ('${i['name']}', _num(i['amount'])),
          ],
          openingDue: f.previousDue,
          openingAdvance: f.advance,
          monthBill: f.amount,
          paid: f.paid,
          netDue: f.totalDue,
          netAdvance: f.advanceLeft,
        ),
        phone: _phone,
        text: '$_customerName - $_monthLabel',
      );
    } catch (e) {
      if (mounted) setState(() => _error = '${T.t('Could not create PDF')}: $e');
    } finally {
      if (mounted) setState(() => _sendingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.94),
      decoration: const BoxDecoration(
        color: Color(0xfff8fafc),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              children: _loading
                  ? [
                      const SizedBox(height: 40),
                      Center(child: DairyMilkLoader.mini(color: _wa, size: 28)),
                      const SizedBox(height: 40),
                    ]
                  : _loadError != null
                      ? [_banner(_loadError!, error: true, action: (T.t('Retry'), _load))]
                      : _body(),
            ),
          ),
          // Send buttons stay in view under the scrolling bill, so nobody scrolls to send.
          if (!_loading && _loadError == null)
            Container(
              padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.of(context).padding.bottom),
              decoration: const BoxDecoration(
                color: Colors.white,
                boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, -3))],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: _actions()),
            ),
        ],
      ),
    );
  }

  Widget _header() => Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 8, 16),
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [_wa, Color(0xff128c7e)]),
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Row(children: [
          CircleAvatar(
            radius: 21,
            backgroundColor: Colors.white.withValues(alpha: 0.18),
            child: Text(
              _customerName.isNotEmpty ? _customerName.characters.first.toUpperCase() : '?',
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(T.t('WhatsApp Message'),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 11.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                _customerNumber.isEmpty ? _customerName : '$_customerName  ·  #$_customerNumber',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              if (_hasValidPhone)
                Text(
                    _phone.length == 12 && _phone.startsWith('91')
                        ? '+91 ${_phone.substring(2, 7)} ${_phone.substring(7)}'
                        : '+$_phone',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
            ]),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, color: Colors.white),
            tooltip: T.t('Close'),
          ),
        ]),
      );

  List<Widget> _body() {
    final f = _figures;
    final block = _blockReason(f);
    return [
      if (_types.length > 1) ...[_typePicker(), const SizedBox(height: 14)],
      if (_success != null) _banner(_success!),
      if (_error != null)
        _banner(_error!, error: true, action: _apiAllowed && block == null ? (T.t('Open in WhatsApp'), _openWhatsApp) : null),
      if (block != null)
        _banner(block, warning: true, action: f.matchesLedger ? null : (T.t('Retry'), _load)),
      _detailsCard(f),
      const SizedBox(height: 14),
      _preview(f),
    ];
  }

  /// Send on WhatsApp / Open in WhatsApp / Send PDF.
  List<Widget> _actions() {
    final block = _blockReason(_figures);
    final busy = _sending || _sendingPdf;
    final canPdf = _apiAllowed && _type == BillType.monthly;
    return [
      if (_apiAllowed) ...[
        _primaryButton(
          icon: LucideIcons.send,
          label: _sending ? T.t('Sending...') : T.t('Send on WhatsApp'),
          busy: _sending,
          onPressed: busy || block != null ? null : _sendViaApi,
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _outlinedButton(
              icon: LucideIcons.messageCircle,
              label: T.t('Open in WhatsApp'),
              onPressed: busy || block != null ? null : _openWhatsApp,
            ),
          ),
          if (canPdf) ...[
            const SizedBox(width: 10),
            Expanded(
              child: _outlinedButton(
                icon: LucideIcons.fileText,
                label: T.t('Send PDF'),
                busy: _sendingPdf,
                onPressed: busy || block != null ? null : _sendPdf,
              ),
            ),
          ],
        ]),
      ] else
        _primaryButton(
          icon: LucideIcons.messageCircle,
          label: T.t('Open in WhatsApp'),
          onPressed: block != null ? null : _openWhatsApp,
        ),
    ];
  }

  Widget _typePicker() => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: const Color(0xffeef2f0),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _line),
        ),
        child: Row(children: [
          for (final t in _types)
            Expanded(
              child: Semantics(
                button: true,
                selected: t == _type,
                child: GestureDetector(
                  onTap: () => setState(() {
                    HapticFeedback.selectionClick();
                    _type = t;
                    _error = null;
                    _success = null;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                    decoration: BoxDecoration(
                      color: t == _type ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: t == _type
                          ? [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 4, offset: const Offset(0, 2))]
                          : null,
                    ),
                    child: Column(children: [
                      Icon(billTypeIcons[t], size: 17, color: t == _type ? _wa : _muted),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          T.t(billTypeLabels[t]!),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: t == _type ? FontWeight.w700 : FontWeight.w500,
                            color: t == _type ? _wa : _muted,
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );

  Widget _detailsCard(BillFigures f) {
    String rs(double v) => '₹${v.toStringAsFixed(2)}';
    final monthly = _type == BillType.monthly;
    final period = switch (_type) {
      BillType.daily => billDate(f.from),
      BillType.monthly => _monthLabel,
      _ => '${billDate(f.from)} → ${billDate(f.to)}',
    };
    Widget row(String label, String value, {Color color = _ink, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(label, style: const TextStyle(fontSize: 13, color: _muted))),
            Text(value, style: TextStyle(fontSize: 13.5, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w600)),
          ]),
        );
    final (bandLabel, bandValue, bandColor) = f.totalDue > 0
        ? (T.t('Total due'), rs(f.totalDue), const Color(0xffb91c1c))
        : f.advanceLeft > 0
            ? (T.t('Advance'), rs(f.advanceLeft), const Color(0xff15803d))
            : (T.t('Fully paid'), rs(0), const Color(0xff15803d));

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(billTypeIcons[_type], size: 16, color: _wa),
          const SizedBox(width: 6),
          Expanded(
            child: Text(T.t('Bill details'),
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _ink)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: const Color(0xffe8f5e9), borderRadius: BorderRadius.circular(20)),
            child: Text(period, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _wa)),
          ),
        ]),
        const Divider(height: 18, color: _line),
        row(T.t('Milk'), '${billQty(f.liters)} L${_type == BillType.daily ? '' : '  ·  ${f.days} ${T.t('days')}'}'),
        row(T.t('Rate'), '${rs(f.rate)} / L'),
        row(T.t('Milk amount'), rs(f.milkAmount)),
        if (f.otherAmount > 0) row(T.t('Other items'), rs(f.otherAmount)),
        row(monthly ? T.t('This month bill') : T.t('Amount'), rs(f.amount), bold: true),
        if (monthly) ...[
          if (f.previousDue > 0) row('+ ${T.t('Previous due')}', rs(f.previousDue), color: const Color(0xffb91c1c)),
          if (f.advance > 0) row('− ${T.t('Previous advance')}', rs(f.advance), color: const Color(0xff15803d)),
          if (f.paid > 0) row('− ${T.t('Paid')}', rs(f.paid), color: const Color(0xff15803d)),
        ],
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bandColor.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: bandColor.withValues(alpha: 0.25)),
          ),
          child: Row(children: [
            Expanded(
              child: Text(bandLabel, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: bandColor)),
            ),
            Text(bandValue, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: bandColor)),
          ]),
        ),
        if (!monthly)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(T.t('Total due is the full account balance today.'),
                style: const TextStyle(fontSize: 11, color: _muted)),
          ),
      ]),
    );
  }

  Widget _preview(BillFigures f) {
    final text = _message(f);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xffece5dd),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xffd1d7db)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(LucideIcons.messageSquare, size: 15, color: _wa),
          const SizedBox(width: 6),
          Expanded(
            child: Text(T.t('Message preview'),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _wa)),
          ),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                SnackBar(content: Text(T.t('Message copied to clipboard')), duration: const Duration(seconds: 2)),
              );
            },
            icon: const Icon(LucideIcons.copy, size: 13, color: _wa),
            label: Text(T.t('Copy'), style: const TextStyle(fontSize: 12, color: _wa)),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          ),
        ]),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 7),
            decoration: const BoxDecoration(
              color: Color(0xffdcf8c6),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(14),
                bottomLeft: Radius.circular(14),
                bottomRight: Radius.circular(14),
              ),
            ),
            child: Text(text, style: const TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xff111b21))),
          ),
        ),
      ]),
    );
  }

  Widget _banner(String text, {bool error = false, bool warning = false, (String, VoidCallback)? action}) {
    final (bg, border, fg, icon) = error
        ? (const Color(0xfffef2f2), const Color(0xfffecaca), const Color(0xff991b1b), LucideIcons.circleAlert)
        : warning
            ? (const Color(0xfffffbeb), const Color(0xfffde68a), const Color(0xff92400e), LucideIcons.info)
            : (const Color(0xffecfdf5), const Color(0xffa7f3d0), const Color(0xff065f46), LucideIcons.circleCheck);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
      child: Row(children: [
        Icon(icon, color: fg, size: 19),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600))),
        if (action != null)
          TextButton(onPressed: action.$2, child: Text(action.$1, style: TextStyle(color: fg, fontWeight: FontWeight.w700))),
      ]),
    );
  }

  Widget _primaryButton({required IconData icon, required String label, VoidCallback? onPressed, bool busy = false}) =>
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: busy ? DairyMilkLoader.mini(color: Colors.white, size: 18) : Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          style: FilledButton.styleFrom(
            backgroundColor: _wa,
            foregroundColor: Colors.white,
            disabledBackgroundColor: Colors.grey.shade300,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      );

  Widget _outlinedButton({required IconData icon, required String label, VoidCallback? onPressed, bool busy = false}) =>
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: busy
            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _wa))
            : Icon(icon, size: 17, color: onPressed == null ? Colors.grey : _waLight),
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: _wa,
          side: BorderSide(color: onPressed == null ? _line : _waLight, width: 1.4),
          padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
}
