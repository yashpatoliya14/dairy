import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_controller.dart';
import '../services/api_service.dart';
import '../widgets/saved_tick.dart';

class DashboardController extends GetxController {
  DashboardController(this.api);

  final ApiService api;
  final customers = <Map<String, dynamic>>[].obs;
  final defaultLiters = 1.0.obs;
  final defaultPrice = 0.0.obs;
  /// Distributor setting: show "other item" inputs in the milk entry dialog.
  final otherItemsEnabled = false.obs;
  /// Subscription plan from GET /settings (status, features, quota, used).
  final plan = <String, dynamic>{}.obs;
  /// Unknown plan (not loaded yet) allows; the server enforces it anyway.
  bool get dailyMessagesAllowed =>
      (plan['features'] as Map?)?['daily'] != false;

  /// The active plan as a checkout selection (Standard monthly when none), in the
  /// same key order the plans screen sends, so cached prices match.
  Map<String, dynamic> get currentPlanSelection {
    final f = Map<String, dynamic>.from(plan['features'] as Map? ?? {});
    final active = plan['status'] == 'active' &&
        const ['starter', 'standard', 'custom'].contains(plan['tier']);
    final tier = active ? '${plan['tier']}' : 'standard';
    return {
      'tier': tier,
      'periodMonths': active && plan['periodMonths'] == 12 ? 12 : 1,
      'weekly': active && f['weekly'] == true,
      if (tier == 'custom') ...{
        // Custom plans start at 301 customers (server rule).
        'customers': math.max(
            301,
            (plan['customers'] as num?)?.toInt() ??
                (customers.isNotEmpty ? customers.length : 301)),
        'biweekly': f['biweekly'] == true,
        'daily': f['daily'] == true,
        'qr': f['qr'] == true,
      },
    };
  }
  final dairyName = ''.obs;
  final ownerName = ''.obs;
  final loading = true.obs;
  final error = ''.obs;
  final searchQuery = ''.obs;

  // Selected date for dashboard view
  final selectedDate = DateTime.now().obs;

  // Summary observables
  final todaySummary = <String, dynamic>{}.obs;
  final todayLiters = 0.0.obs;
  final todayTotalAmount = 0.0.obs;
  final todayEntriesDone = 0.obs;
  final todayMissingCount = 0.obs;
  final todayTotalCustomers = 0.obs;
  final todaySentCount = 0.obs;
  /// Weekly/monthly/other bills sent that day (server tracks the current day only).
  final todayBillSentCount = 0.obs;

  /// Customers told today: daily messages sent or opened, plus other bills sent.
  int get notifiedCount => todaySentCount.value + todayOpenedCount.value + todayBillSentCount.value;
  final todayOpenedCount = 0.obs;
  final todayPendingCount = 0.obs;
  final todayFailedCount = 0.obs;
  final todayNotSentCount = 0.obs;
  final dailyCustomerItems = <Map<String, dynamic>>[].obs;

  // Daily list filter: 'all', 'completed' - defaults to 'all'
  final dailyFilter = 'all'.obs;

  static const _cacheDairyNameKey = 'dash_cache_dairy_name';
  static const _cacheOwnerNameKey = 'dash_cache_owner_name';
  static const _cacheDefaultLitersKey = 'dash_cache_default_liters';
  static const _cacheDefaultPriceKey = 'dash_cache_default_price';
  static const _cacheCustomersKey = 'dash_cache_customers';
  static const _cacheTodaySummaryKey = 'dash_cache_today_summary';
  static const _cacheOtherItemsKey = 'dash_cache_other_items_enabled';
  static const _cachePlanKey = 'dash_cache_plan';

  // Last server copies; the observables show these plus entries still in the outbox.
  List<Map<String, dynamic>> _serverCustomers = [];
  Map<String, dynamic> _serverDay = {};
  String _serverDayDate = '';

  bool get isSelectedDateToday {
    final now = DateTime.now();
    final d = selectedDate.value;
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  String get formattedSelectedDate {
    final d = selectedDate.value;
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  bool get _isUpdatePending {
    if (Get.isRegistered<AppController>()) {
      return Get.find<AppController>().updateService.hasUpdate.value;
    }
    return false;
  }

  /// Completes once cached data is on screen, so startup needn't wait on the network.
  late final Future<void> hydrated;

  StreamSubscription<Map<String, dynamic>>? _deliveries;

  @override
  void onInit() {
    super.onInit();
    _deliveries = api.deliveredEntries.listen(_onEntryDelivered);
    hydrated = _prehydrateFromCache();
    hydrated.then((_) => load());
  }

  @override
  void onClose() {
    _deliveries?.cancel();
    super.onClose();
  }

  /// Runs [read] again while entries reached the server during it: such a reply may
  /// predate them, and they have already left the outbox, so showing it would hide them.
  Future<T> _freshRead<T>(Future<T> Function() read) async {
    while (true) {
      final seen = api.entriesDelivered;
      final result = await read();
      if (seen == api.entriesDelivered) return result;
    }
  }

  Future<void> _prehydrateFromCache() async {
    try {
      await api.loadOutbox(); // queued entries must be on screen from the first frame
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      final dName = prefs.getString(_cacheDairyNameKey);
      final oName = prefs.getString(_cacheOwnerNameKey);
      final dLiters = prefs.getDouble(_cacheDefaultLitersKey);
      final dPrice = prefs.getDouble(_cacheDefaultPriceKey);
      final custRaw = prefs.getString(_cacheCustomersKey);
      final sumRaw = prefs.getString(_cacheTodaySummaryKey);

      if (dName != null && dName.isNotEmpty) dairyName.value = dName;
      if (oName != null && oName.isNotEmpty) ownerName.value = oName;
      if (dLiters != null) defaultLiters.value = dLiters;
      if (dPrice != null) defaultPrice.value = dPrice;
      otherItemsEnabled.value = prefs.getBool(_cacheOtherItemsKey) ?? false;
      final planRaw = prefs.getString(_cachePlanKey);
      if (planRaw != null && plan.isEmpty) {
        plan.assignAll(Map<String, dynamic>.from(jsonDecode(planRaw) as Map));
      }

      if (custRaw != null && custRaw.isNotEmpty) {
        final decoded = jsonDecode(custRaw);
        if (decoded is List) {
          _setCustomers(
            decoded
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList(),
          );
        }
      }

      if (sumRaw != null && sumRaw.isNotEmpty) {
        final decoded = jsonDecode(sumRaw);
        if (decoded is Map) {
          _applySummaryData(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (dairyName.value.isNotEmpty) {
        await prefs.setString(_cacheDairyNameKey, dairyName.value);
      }
      if (ownerName.value.isNotEmpty) {
        await prefs.setString(_cacheOwnerNameKey, ownerName.value);
      }
      await prefs.setDouble(_cacheDefaultLitersKey, defaultLiters.value);
      await prefs.setDouble(_cacheDefaultPriceKey, defaultPrice.value);
      await prefs.setBool(_cacheOtherItemsKey, otherItemsEnabled.value);
      // Server copies only: the outbox is laid over them again on the next start.
      if (_serverCustomers.isNotEmpty) {
        await prefs.setString(_cacheCustomersKey, jsonEncode(_serverCustomers));
      }
      if (_serverDay.isNotEmpty && isSelectedDateToday) {
        await prefs.setString(_cacheTodaySummaryKey, jsonEncode(_serverDay));
      }
      if (plan.isNotEmpty) {
        await prefs.setString(_cachePlanKey, jsonEncode(plan));
      }
    } catch (_) {}
  }

  static Future<void> clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cacheDairyNameKey);
      await prefs.remove(_cacheOwnerNameKey);
      await prefs.remove(_cacheDefaultLitersKey);
      await prefs.remove(_cacheDefaultPriceKey);
      await prefs.remove(_cacheCustomersKey);
      await prefs.remove(_cacheTodaySummaryKey);
      await prefs.remove(_cacheOtherItemsKey);
      await prefs.remove(_cachePlanKey);
    } catch (_) {}
  }

  Future<void>? _inFlightLoad;

  Future<void> load() {
    if (_inFlightLoad != null) return _inFlightLoad!;
    _inFlightLoad = _performLoad().whenComplete(() {
      _inFlightLoad = null;
    });
    return _inFlightLoad!;
  }

  Future<void> _performLoad() async {
    if (customers.isEmpty) {
      loading.value = true;
    }
    error.value = '';

    // Check for updates in background without stalling data loading
    if (Get.isRegistered<AppController>()) {
      final appCtrl = Get.find<AppController>();
      unawaited(appCtrl.updateService.checkForUpdate(silent: true).then((updateInfo) {
        if (updateInfo != null && updateInfo.isUpdateAvailable) {
          appCtrl.updateService.navigateToUpdateScreen(updateInfo);
        }
      }));
    }

    if (_isUpdatePending) {
      loading.value = false;
      return;
    }

    // Background: every customer's bills + entries for this month, so their screens open instantly.
    unawaited(api.prefetchMonthBundle());

    try {
      // 1. Instant single-roundtrip bootstrap (profile, settings, customers, todaySummary)
      final bootstrap = await _freshRead(
          () => api.getBootstrapData(date: formattedSelectedDate));
      _applyBootstrap(bootstrap);
      // Price of the user's plan, so "Change plan" opens with it already there.
      unawaited(api.planQuote(currentPlanSelection).then((_) {}, onError: (_) {}));
    } catch (_) {
      // 2. Parallel graceful fallback
      await Future.wait([
        loadCustomers(),
        loadSettings(),
        loadProfile(),
        loadTodaySummary(),
      ]);
    } finally {
      loading.value = false;
      _saveCache();
    }
  }

  void _applyBootstrap(Map<String, dynamic> data) {
    if (data['profile'] is Map) {
      final profile = Map<String, dynamic>.from(data['profile'] as Map);
      dairyName.value = '${profile['dairyName'] ?? ''}'.trim();
      ownerName.value =
          '${profile['name'] ?? profile['fullName'] ?? ''}'.trim();
    }
    if (data['settings'] is Map) {
      final settings = Map<String, dynamic>.from(data['settings'] as Map);
      defaultLiters.value = _asDouble(settings['defaultLiters'], 1.0);
      defaultPrice.value = _asDouble(settings['defaultPrice'], 0.0);
      otherItemsEnabled.value = settings['otherItemsEnabled'] == true;
      if (settings['plan'] is Map) {
        plan.assignAll(Map<String, dynamic>.from(settings['plan'] as Map));
      }
    }
    if (data['customers'] is List) {
      final rawList = (data['customers'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      rawList.sort((a, b) {
        final aNum = int.tryParse(
                '${a['uniqueNumber'] ?? a['customerNumber'] ?? ''}') ??
            999999;
        final bNum = int.tryParse(
                '${b['uniqueNumber'] ?? b['customerNumber'] ?? ''}') ??
            999999;
        return aNum.compareTo(bNum);
      });
      _setCustomers(rawList);
    }
    if (data['todaySummary'] is Map) {
      _applySummaryData(
        Map<String, dynamic>.from(data['todaySummary'] as Map),
      );
    }
  }

  void setDailyFilter(String filter) {
    dailyFilter.value = filter;
  }

  /// True while a different day's figures are loading after a date switch.
  final dateLoading = false.obs;

  Future<void> setSelectedDate(DateTime date) async {
    if (_isUpdatePending) return;
    selectedDate.value = date;
    dateLoading.value = true;
    final requested = formattedSelectedDate;
    await loadTodaySummary();
    // A quicker later tap may already own the loader; only the latest date clears it.
    if (formattedSelectedDate == requested) dateLoading.value = false;
  }

  Future<void> previousDay() async {
    if (_isUpdatePending) return;
    await setSelectedDate(selectedDate.value.subtract(const Duration(days: 1)));
  }

  Future<void> nextDay() async {
    if (_isUpdatePending) return;
    await setSelectedDate(selectedDate.value.add(const Duration(days: 1)));
  }

  Future<void> goToToday() async {
    if (_isUpdatePending) return;
    await setSelectedDate(DateTime.now());
  }

  void _applySummaryData(Map<String, dynamic> summaryRes) {
    _serverDay = summaryRes;
    _serverDayDate = formattedSelectedDate;
    _renderDay();
  }

  void _setCustomers(List<Map<String, dynamic>> list) {
    _serverCustomers = list;
    _renderCustomers();
  }

  /// Re-shows the day list, totals and customer list with queued entries applied.
  void refreshQueuedEntries() {
    _renderDay();
    _renderCustomers();
  }

  static double _r2(double v) => (v * 100).round() / 100;

  /// [day] with one customer's entry replaced by `next(old)`, totals shifted to match.
  static Map<String, dynamic> _patchDay(
      Map<String, dynamic> day, String customerId, Map Function(Map? old) next) {
    final items = (day['customers'] as List? ?? const []).whereType<Map>().toList();
    final at = items.indexWhere((i) => '${(i['customer'] as Map?)?['id']}' == customerId);
    if (at < 0) return day;
    final item = Map<String, dynamic>.from(items[at]);
    final old = item['entry'] as Map?;
    final had = item['hasEntry'] == true || old != null;
    final entry = next(old);
    items[at] = item
      ..['entry'] = entry
      ..['hasEntry'] = true;
    final summary = Map<String, dynamic>.from(day['summary'] as Map? ?? {});
    double n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    summary['totalLiters'] =
        _r2(n(summary['totalLiters']) + n(entry['liters']) - n(old?['liters']));
    summary['totalAmount'] =
        _r2(n(summary['totalAmount']) + n(entry['total']) - n(old?['total']));
    if (!had) {
      final done = int.tryParse('${summary['completedEntriesCount']}') ?? 0;
      final missing = int.tryParse('${summary['missingEntriesCount']}') ?? 0;
      summary['completedEntriesCount'] = done + 1;
      summary['missingEntriesCount'] = missing > 0 ? missing - 1 : 0;
    }
    return {...day, 'customers': items, 'summary': summary};
  }

  /// Customer list row with today's entry replaced by `next(old)`.
  static Map<String, dynamic> _patchCustomerToday(
      Map<String, dynamic> c, Map Function(Map? old) next) {
    final entry = next(c['hasTodayEntry'] == true && c['todayLiters'] != null
        ? {'liters': c['todayLiters'], 'price': c['todayPrice'], 'total': c['todayTotal']}
        : null);
    return {
      ...c,
      'hasTodayEntry': true,
      'todayLiters': entry['liters'],
      'todayPrice': entry['price'],
      'todayTotal': entry['total'],
    };
  }

  static String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _renderDay() {
    var day = _serverDay;
    if (day.isNotEmpty) {
      for (final q in api.queuedEntries(date: _serverDayDate)) {
        day = _patchDay(day, '${q['customerId']}', (old) => ApiService.mergeEntry(old, q));
      }
    }
    _showDay(day);
  }

  void _renderCustomers() {
    final queued = api.queuedEntries(date: _ymd(DateTime.now()));
    if (queued.isEmpty) return customers.assignAll(_serverCustomers);
    customers.assignAll([
      for (final c in _serverCustomers)
        queued.fold<Map<String, dynamic>>(
          c,
          (row, q) => q['customerId'] == '${c['id'] ?? c['cid'] ?? ''}'
              ? _patchCustomerToday(row, (old) => ApiService.mergeEntry(old, q))
              : row,
        ),
    ]);
  }

  /// The server accepted an entry: write its saved numbers into the server copies,
  /// so the screen stays right even if a read started before it is still on its way.
  void _onEntryDelivered(Map<String, dynamic> saved) {
    final id = '${saved['customerId']}';
    Map server(Map? old) => {...?old, 'liters': saved['liters'], 'price': saved['price'], 'total': saved['total']};
    if (saved['entryDate'] == _serverDayDate && _serverDay.isNotEmpty) {
      _serverDay = _patchDay(_serverDay, id, server);
    }
    if (saved['entryDate'] == _ymd(DateTime.now())) {
      _serverCustomers = [
        for (final c in _serverCustomers)
          '${c['id'] ?? c['cid'] ?? ''}' == id ? _patchCustomerToday(c, server) : c,
      ];
    }
    refreshQueuedEntries();
    _saveCache();
  }

  void _showDay(Map<String, dynamic> summaryRes) {
    todaySummary.assignAll(summaryRes);
    final summary = summaryRes['summary'] as Map? ?? {};
    todayLiters.value = _asDouble(summary['totalLiters'], 0.0);
    todayTotalAmount.value = _asDouble(summary['totalAmount'], 0.0);
    todayEntriesDone.value =
        int.tryParse('${summary['completedEntriesCount']}') ?? 0;
    todayMissingCount.value =
        int.tryParse('${summary['missingEntriesCount']}') ?? 0;
    todayTotalCustomers.value =
        int.tryParse('${summary['totalCustomers']}') ?? customers.length;
    todaySentCount.value = int.tryParse('${summary['sentCount']}') ?? 0;
    todayBillSentCount.value = int.tryParse('${summary['billSentCount']}') ?? 0;
    todayOpenedCount.value = int.tryParse('${summary['openedCount']}') ?? 0;
    todayPendingCount.value = int.tryParse('${summary['pendingCount']}') ?? 0;
    todayFailedCount.value = int.tryParse('${summary['failedCount']}') ?? 0;
    todayNotSentCount.value = int.tryParse('${summary['notSentCount']}') ?? 0;

    final rawList = (summaryRes['customers'] as List? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    rawList.sort((a, b) {
      final cA = a['customer'] as Map? ?? {};
      final cB = b['customer'] as Map? ?? {};
      final rawNumA = '${cA['uniqueNumber'] ?? cA['customerNumber'] ?? ''}'.trim();
      final rawNumB = '${cB['uniqueNumber'] ?? cB['customerNumber'] ?? ''}'.trim();
      final aNum = int.tryParse(rawNumA.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
      final bNum = int.tryParse(rawNumB.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
      if (aNum != bNum) return aNum.compareTo(bNum);
      return '${cA['name']}'.compareTo('${cB['name']}');
    });
    dailyCustomerItems.assignAll(rawList);
  }

  Future<void> loadTodaySummary() async {
    if (_isUpdatePending) return;
    try {
      final requested = formattedSelectedDate;
      final summaryRes = await _freshRead(() => api.getDailySummary(date: requested));
      // Drop a slow response for a day the user already switched away from.
      if (requested != formattedSelectedDate) return;
      _applySummaryData(summaryRes);
      if (isSelectedDateToday) {
        _saveCache();
      }
    } catch (_) {
      // Non-blocking fallback
    }
  }

  Future<void> loadProfile() async {
    if (_isUpdatePending) return;
    try {
      final profile = await api.getProfile();
      dairyName.value = '${profile['dairyName'] ?? ''}'.trim();
      ownerName.value = '${profile['name'] ?? profile['fullName'] ?? ''}'
          .trim();
      _saveCache();
    } catch (exception) {
      error.value = error.value.isEmpty ? exception.toString() : error.value;
    }
  }

  Future<void> loadCustomers() async {
    if (_isUpdatePending) return;
    try {
      final list = await _freshRead(api.getCustomers);
      list.sort((a, b) {
        final rawNumA = '${a['uniqueNumber'] ?? a['customerNumber'] ?? ''}'.trim();
        final rawNumB = '${b['uniqueNumber'] ?? b['customerNumber'] ?? ''}'.trim();
        final aNum = int.tryParse(rawNumA.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        final bNum = int.tryParse(rawNumB.replaceAll(RegExp(r'[^0-9]'), '')) ?? 999999;
        if (aNum != bNum) return aNum.compareTo(bNum);
        return '${a['name']}'.compareTo('${b['name']}');
      });
      _setCustomers(list);
      _saveCache();
    } catch (exception) {
      error.value = exception.toString();
    }
  }

  Future<void> loadSettings() async {
    if (_isUpdatePending) return;
    try {
      final settings = await api.getSettings();
      defaultLiters.value = _asDouble(settings['defaultLiters'], 1);
      defaultPrice.value = _asDouble(settings['defaultPrice'], 0);
      otherItemsEnabled.value = settings['otherItemsEnabled'] == true;
      if (settings['plan'] is Map) {
        plan.assignAll(Map<String, dynamic>.from(settings['plan'] as Map));
      }
      _saveCache();
    } catch (exception) {
      error.value = exception.toString();
    }
  }

  /// Flips the switch instantly; reverts if the server rejects it.
  Future<bool> setOtherItemsEnabled(bool enabled) async {
    final previous = otherItemsEnabled.value;
    otherItemsEnabled.value = enabled;
    try {
      await api.setOtherItemsEnabled(enabled);
      _saveCache();
      return true;
    } catch (_) {
      otherItemsEnabled.value = previous;
      return false;
    }
  }

  /// Saves an other item for [customerId] on [date] (default: the selected date).
  Future<bool> saveOtherItem(
    String customerId,
    String name,
    double amount, {
    DateTime? date,
  }) async {
    try {
      await api.addOtherItem(
        customerId,
        date: date ?? selectedDate.value,
        name: name,
        amount: amount,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> saveCustomerMilkEntry(
    String customerId,
    double liters,
    double price, {
    DateTime? date,
    String? mode,
  }) async {
    try {
      await api.queueMilkEntry(
        customerId,
        date: date ?? selectedDate.value,
        liters: liters,
        price: price,
        mode: mode,
      );
      // Stored on the phone: show it now; the server copy replaces it once it is in.
      refreshQueuedEntries();
      unawaited(api.flushOutbox().then((_) {
        // Kept on the phone but the send failed (offline): warn with the not-saved buzz.
        if (api.pendingEntries.value > 0) notSavedBuzz();
        return loadTodaySummary();
      }));
      return true;
    } catch (_) {
      return false;
    }
  }

  void setSearch(String value) =>
      searchQuery.value = value.trim().toLowerCase();

  double _asDouble(dynamic value, double fallback) {
    if (value is num) return value.toDouble();
    return double.tryParse('$value') ?? fallback;
  }
}
