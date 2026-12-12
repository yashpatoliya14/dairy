import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/app_update/app_update_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/utils/json.dart';
import 'package:dairy/ui/saved_tick.dart';

double _asDouble(dynamic value, double fallback) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

int _asInt(dynamic value) => int.tryParse('$value') ?? 0;

/// Everything the dashboard, customer list, daily list and plan cards show.
@immutable
class DashboardState {
  const DashboardState({
    required this.selectedDate,
    this.customers = const [],
    this.defaultLiters = 1.0,
    this.defaultPrice = 0.0,
    this.otherItemsEnabled = false,
    this.plan = const {},
    this.dairyName = '',
    this.ownerName = '',
    this.loading = true,
    this.error = '',
    this.todaySummary = const {},
    this.dailyCustomerItems = const [],
    this.dateLoading = false,
  });

  final List<Map<String, dynamic>> customers;
  final double defaultLiters;
  final double defaultPrice;
  /// Distributor setting: show "other item" inputs in the milk entry dialog.
  final bool otherItemsEnabled;
  /// Subscription plan from GET /settings (status, features, quota, used).
  final Map<String, dynamic> plan;
  final String dairyName;
  final String ownerName;
  final bool loading;
  final String error;
  /// Day shown on the dashboard.
  final DateTime selectedDate;
  /// Server day summary for [selectedDate], with entries still in the outbox laid over it.
  final Map<String, dynamic> todaySummary;
  /// The day's customers, sorted by customer number.
  final List<Map<String, dynamic>> dailyCustomerItems;
  /// True while a different day's figures are loading after a date switch.
  final bool dateLoading;

  Map get _summary => todaySummary['summary'] as Map? ?? const {};
  double get todayLiters => _asDouble(_summary['totalLiters'], 0.0);
  double get todayTotalAmount => _asDouble(_summary['totalAmount'], 0.0);
  int get todayEntriesDone => _asInt(_summary['completedEntriesCount']);
  int get todayMissingCount => _asInt(_summary['missingEntriesCount']);
  int get todayTotalCustomers =>
      int.tryParse('${_summary['totalCustomers']}') ?? customers.length;
  int get todaySentCount => _asInt(_summary['sentCount']);
  /// Weekly/monthly/other bills sent that day (server tracks the current day only).
  int get todayBillSentCount => _asInt(_summary['billSentCount']);
  int get todayOpenedCount => _asInt(_summary['openedCount']);
  int get todayPendingCount => _asInt(_summary['pendingCount']);
  int get todayFailedCount => _asInt(_summary['failedCount']);
  int get todayNotSentCount => _asInt(_summary['notSentCount']);

  /// Customers told today: daily messages sent or opened, plus other bills sent.
  int get notifiedCount => todaySentCount + todayOpenedCount + todayBillSentCount;

  /// Unknown plan (not loaded yet) allows; the server enforces it anyway.
  bool get dailyMessagesAllowed => (plan['features'] as Map?)?['daily'] != false;

  /// The active plan as a checkout selection (Standard monthly when none), in the
  /// same key order the plans screen sends, so cached prices match.
  Map<String, dynamic> get currentPlanSelection {
    final active = plan['status'] == 'active' &&
        const ['starter', 'standard', 'custom'].contains(plan['tier']);
    final tier = active ? '${plan['tier']}' : 'standard';
    // Custom plans are 300, 400, 500... customers (server rule): round up to the next 100.
    final count = (plan['customers'] as num?)?.toInt() ?? customers.length;
    return {
      'tier': tier,
      'periodMonths': active && plan['periodMonths'] == 12 ? 12 : 1,
      if (tier == 'custom') 'customers': math.max(300, ((count + 99) ~/ 100) * 100),
    };
  }

  bool get isSelectedDateToday {
    final now = DateTime.now();
    final d = selectedDate;
    return d.year == now.year && d.month == now.month && d.day == now.day;
  }

  String get formattedSelectedDate => DashboardNotifier._ymd(selectedDate);

  DashboardState copyWith({
    List<Map<String, dynamic>>? customers,
    double? defaultLiters,
    double? defaultPrice,
    bool? otherItemsEnabled,
    Map<String, dynamic>? plan,
    String? dairyName,
    String? ownerName,
    bool? loading,
    String? error,
    DateTime? selectedDate,
    Map<String, dynamic>? todaySummary,
    List<Map<String, dynamic>>? dailyCustomerItems,
    bool? dateLoading,
  }) =>
      DashboardState(
        customers: customers ?? this.customers,
        defaultLiters: defaultLiters ?? this.defaultLiters,
        defaultPrice: defaultPrice ?? this.defaultPrice,
        otherItemsEnabled: otherItemsEnabled ?? this.otherItemsEnabled,
        plan: plan ?? this.plan,
        dairyName: dairyName ?? this.dairyName,
        ownerName: ownerName ?? this.ownerName,
        loading: loading ?? this.loading,
        error: error ?? this.error,
        selectedDate: selectedDate ?? this.selectedDate,
        todaySummary: todaySummary ?? this.todaySummary,
        dailyCustomerItems: dailyCustomerItems ?? this.dailyCustomerItems,
        dateLoading: dateLoading ?? this.dateLoading,
      );
}

/// Dashboard data for the signed-in user. Widgets watch it (use `select` for single fields);
/// code outside widgets reads it through `appContainer`.
final dashboardProvider =
    NotifierProvider<DashboardNotifier, DashboardState>(DashboardNotifier.new);

/// For code outside widgets and screens not migrated yet: the dashboard notifier, or null
/// when nothing created it (a screen opened on its own, as in tests).
DashboardNotifier? dashboardOrNull() => appContainer.read(dashboardProvider.exists)
    ? appContainer.read(dashboardProvider.notifier)
    : null;

/// Current dashboard data, or null when nothing created it (see [dashboardOrNull]).
DashboardState? dashboardStateOrNull() =>
    appContainer.read(dashboardProvider.exists) ? appContainer.read(dashboardProvider) : null;

/// Loads and caches the dashboard data. Nothing is fetched until [start] (the home screen
/// and login call it), so code that only peeks at the state never triggers a load.
/// Logout calls `invalidate(dashboardProvider)`: loads still running for the old user
/// see their [Ref] unmounted and drop their results.
class DashboardNotifier extends Notifier<DashboardState> {
  late ApiService api;

  static const _cacheDairyNameKey = 'dash_cache_dairy_name';
  static const _cacheOwnerNameKey = 'dash_cache_owner_name';
  static const _cacheDefaultLitersKey = 'dash_cache_default_liters';
  static const _cacheDefaultPriceKey = 'dash_cache_default_price';
  static const _cacheCustomersKey = 'dash_cache_customers';
  static const _cacheTodaySummaryKey = 'dash_cache_today_summary';
  static const _cacheOtherItemsKey = 'dash_cache_other_items_enabled';
  static const _cachePlanKey = 'dash_cache_plan';

  // Last server copies; the state shows these plus entries still in the outbox.
  List<Map<String, dynamic>> _serverCustomers = [];
  Map<String, dynamic> _serverDay = {};
  String _serverDayDate = '';
  Future<void>? _started;
  Future<void>? _inFlightLoad;

  @override
  DashboardState build() {
    api = ref.read(apiProvider);
    // The notifier object survives a rebuild (logout): start clean.
    _serverCustomers = [];
    _serverDay = {};
    _serverDayDate = '';
    _started = null;
    _inFlightLoad = null;
    final deliveries = api.deliveredEntries.listen(_onEntryDelivered);
    ref.onDispose(deliveries.cancel);
    return DashboardState(selectedDate: DateTime.now());
  }

  /// Gone (logout, tests) or an update must be installed first: load nothing.
  bool get _blocked => !ref.mounted || ref.read(appUpdateServiceProvider).hasUpdate.value;

  /// Shows the cached data, then loads from the server. Runs once; later calls return the
  /// same future, which completes once cached data is on screen.
  Future<void> start() {
    return _started ??= _prehydrateFromCache()..then((_) => load());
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
    final live = ref;
    try {
      await api.loadOutbox(); // queued entries must be on screen from the first frame
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!live.mounted) return;
      final dName = prefs.getString(_cacheDairyNameKey);
      final oName = prefs.getString(_cacheOwnerNameKey);
      final dLiters = prefs.getDouble(_cacheDefaultLitersKey);
      final dPrice = prefs.getDouble(_cacheDefaultPriceKey);
      final custRaw = prefs.getString(_cacheCustomersKey);
      final sumRaw = prefs.getString(_cacheTodaySummaryKey);
      final planRaw = prefs.getString(_cachePlanKey);

      state = state.copyWith(
        dairyName: dName != null && dName.isNotEmpty ? dName : null,
        ownerName: oName != null && oName.isNotEmpty ? oName : null,
        defaultLiters: dLiters,
        defaultPrice: dPrice,
        otherItemsEnabled: prefs.getBool(_cacheOtherItemsKey) ?? false,
        plan: planRaw != null && state.plan.isEmpty
            ? Map<String, dynamic>.from(jsonDecode(planRaw) as Map)
            : null,
      );

      if (custRaw != null && custRaw.isNotEmpty) {
        final decoded = await decodeJson(custRaw);
        if (!live.mounted) return;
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
        final decoded = await decodeJson(sumRaw);
        if (!live.mounted) return;
        if (decoded is Map) {
          _applySummaryData(Map<String, dynamic>.from(decoded));
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCache() async {
    // Snapshot first: the provider may be gone by the time prefs is ready.
    final s = state;
    final serverCustomers = _serverCustomers;
    final serverDay = _serverDay;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (s.dairyName.isNotEmpty) {
        await prefs.setString(_cacheDairyNameKey, s.dairyName);
      }
      if (s.ownerName.isNotEmpty) {
        await prefs.setString(_cacheOwnerNameKey, s.ownerName);
      }
      await prefs.setDouble(_cacheDefaultLitersKey, s.defaultLiters);
      await prefs.setDouble(_cacheDefaultPriceKey, s.defaultPrice);
      await prefs.setBool(_cacheOtherItemsKey, s.otherItemsEnabled);
      // Server copies only: the outbox is laid over them again on the next start.
      if (serverCustomers.isNotEmpty) {
        await prefs.setString(_cacheCustomersKey, jsonEncode(serverCustomers));
      }
      if (serverDay.isNotEmpty && s.isSelectedDateToday) {
        await prefs.setString(_cacheTodaySummaryKey, jsonEncode(serverDay));
      }
      if (s.plan.isNotEmpty) {
        await prefs.setString(_cachePlanKey, jsonEncode(s.plan));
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

  Future<void> load() {
    final running = _inFlightLoad;
    if (running != null) return running;
    late final Future<void> f;
    f = _performLoad().whenComplete(() {
      if (identical(_inFlightLoad, f)) _inFlightLoad = null;
    });
    return _inFlightLoad = f;
  }

  Future<void> _performLoad() async {
    final live = ref;
    state = state.copyWith(loading: state.customers.isEmpty ? true : null, error: '');

    // Check for updates in background without stalling data loading
    final updateService = ref.read(appUpdateServiceProvider);
    unawaited(updateService.checkForUpdate(silent: true).then((updateInfo) {
      if (updateInfo != null && updateInfo.isUpdateAvailable) {
        updateService.navigateToUpdateScreen(updateInfo);
      }
    }));

    if (_blocked) {
      state = state.copyWith(loading: false);
      return;
    }

    // Background: every customer's bills + entries for this month, so their screens open instantly.
    unawaited(api.prefetchMonthBundle());

    try {
      // 1. Instant single-roundtrip bootstrap (profile, settings, customers, todaySummary)
      final date = state.formattedSelectedDate;
      final bootstrap = await _freshRead(() => api.getBootstrapData(date: date));
      if (!live.mounted) return;
      _applyBootstrap(bootstrap);
      // Price of the user's plan, so "Change plan" opens with it already there.
      unawaited(api.planQuote(state.currentPlanSelection).then((_) {}, onError: (_) {}));
    } catch (_) {
      if (!live.mounted) return;
      // 2. Parallel graceful fallback
      await Future.wait([
        loadCustomers(),
        loadSettings(),
        loadProfile(),
        loadTodaySummary(),
      ]);
    } finally {
      if (live.mounted) {
        state = state.copyWith(loading: false);
        _saveCache();
      }
    }
  }

  void _applyBootstrap(Map<String, dynamic> data) {
    if (data['profile'] is Map) {
      final profile = Map<String, dynamic>.from(data['profile'] as Map);
      state = state.copyWith(
        dairyName: '${profile['dairyName'] ?? ''}'.trim(),
        ownerName: '${profile['name'] ?? profile['fullName'] ?? ''}'.trim(),
      );
    }
    if (data['settings'] is Map) {
      _applySettings(Map<String, dynamic>.from(data['settings'] as Map));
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

  void _applySettings(Map<String, dynamic> settings) {
    state = state.copyWith(
      defaultLiters: _asDouble(settings['defaultLiters'], 1.0),
      defaultPrice: _asDouble(settings['defaultPrice'], 0.0),
      otherItemsEnabled: settings['otherItemsEnabled'] == true,
      plan: settings['plan'] is Map
          ? Map<String, dynamic>.from(settings['plan'] as Map)
          : null,
    );
  }

  Future<void> setSelectedDate(DateTime date) async {
    if (_blocked) return;
    final live = ref;
    state = state.copyWith(selectedDate: date, dateLoading: true);
    final requested = state.formattedSelectedDate;
    await loadTodaySummary();
    // A quicker later tap may already own the loader; only the latest date clears it.
    if (live.mounted && state.formattedSelectedDate == requested) {
      state = state.copyWith(dateLoading: false);
    }
  }

  Future<void> previousDay() async {
    if (_blocked) return;
    await setSelectedDate(state.selectedDate.subtract(const Duration(days: 1)));
  }

  Future<void> nextDay() async {
    if (_blocked) return;
    await setSelectedDate(state.selectedDate.add(const Duration(days: 1)));
  }

  Future<void> goToToday() async {
    if (_blocked) return;
    await setSelectedDate(DateTime.now());
  }

  void _applySummaryData(Map<String, dynamic> summaryRes) {
    _serverDay = summaryRes;
    _serverDayDate = state.formattedSelectedDate;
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
    if (queued.isEmpty) {
      state = state.copyWith(customers: List.of(_serverCustomers));
      return;
    }
    state = state.copyWith(customers: [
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
    state = state.copyWith(
      todaySummary: Map<String, dynamic>.of(summaryRes),
      dailyCustomerItems: rawList,
    );
  }

  Future<void> loadTodaySummary() async {
    if (_blocked) return;
    final live = ref;
    try {
      final requested = state.formattedSelectedDate;
      final summaryRes = await _freshRead(() => api.getDailySummary(date: requested));
      // Drop a slow response for a day the user already switched away from.
      if (!live.mounted || requested != state.formattedSelectedDate) return;
      _applySummaryData(summaryRes);
      if (state.isSelectedDateToday) {
        _saveCache();
      }
    } catch (_) {
      // Non-blocking fallback
    }
  }

  Future<void> loadProfile() async {
    if (_blocked) return;
    final live = ref;
    try {
      final profile = await api.getProfile();
      if (!live.mounted) return;
      setNames(
        dairyName: '${profile['dairyName'] ?? ''}'.trim(),
        ownerName: '${profile['name'] ?? profile['fullName'] ?? ''}'.trim(),
      );
      _saveCache();
    } catch (exception) {
      if (!live.mounted) return;
      if (state.error.isEmpty) state = state.copyWith(error: exception.toString());
    }
  }

  Future<void> loadCustomers() async {
    if (_blocked) return;
    final live = ref;
    try {
      final list = await _freshRead(api.getCustomers);
      if (!live.mounted) return;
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
      if (live.mounted) state = state.copyWith(error: exception.toString());
    }
  }

  Future<void> loadSettings() async {
    if (_blocked) return;
    final live = ref;
    try {
      final settings = await api.getSettings();
      if (!live.mounted) return;
      _applySettings(settings);
      _saveCache();
    } catch (exception) {
      if (live.mounted) state = state.copyWith(error: exception.toString());
    }
  }

  /// Shows names saved on the profile page before the server copy comes back.
  void setNames({String? dairyName, String? ownerName}) {
    state = state.copyWith(dairyName: dairyName, ownerName: ownerName);
  }

  /// Shows default liters/price saved on the settings page before the server copy comes back.
  void setDefaults({required double liters, required double price}) {
    state = state.copyWith(defaultLiters: liters, defaultPrice: price);
  }

  @visibleForTesting
  void setPlan(Map<String, dynamic> plan) {
    state = state.copyWith(plan: Map<String, dynamic>.of(plan));
  }

  /// Flips the switch instantly; reverts if the server rejects it.
  Future<bool> setOtherItemsEnabled(bool enabled) async {
    final live = ref;
    final previous = state.otherItemsEnabled;
    state = state.copyWith(otherItemsEnabled: enabled);
    try {
      await api.setOtherItemsEnabled(enabled);
      if (live.mounted) _saveCache();
      return true;
    } catch (_) {
      if (live.mounted) state = state.copyWith(otherItemsEnabled: previous);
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
        date: date ?? state.selectedDate,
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
    final live = ref;
    try {
      await api.queueMilkEntry(
        customerId,
        date: date ?? state.selectedDate,
        liters: liters,
        price: price,
        mode: mode,
      );
      if (!live.mounted) return true;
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
}
