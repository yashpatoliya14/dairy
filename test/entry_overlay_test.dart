import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/entries/state/monthly_entries_notifier.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Offline phone: entries stay in the outbox, reads return the server's (older) data.
class _OfflineApi extends ApiService {
  _OfflineApi() : super(baseUrl: 'http://localhost:3000');

  @override
  bool get hasSession => false;

  @override
  Future<Map<String, dynamic>> getBootstrapData({String? date}) async =>
      throw const ApiException(0, 'offline');

  @override
  Future<Map<String, dynamic>> getDailySummary({String? date, bool showLoader = false}) async => {
        'summary': {
          'totalLiters': 10.0,
          'totalAmount': 600.0,
          'completedEntriesCount': 1,
          'missingEntriesCount': 1,
        },
        'customers': [
          {
            'customer': {'id': 'c1', 'name': 'One', 'uniqueNumber': '1'},
            'entry': {'liters': 2.5, 'price': 60.0, 'total': 150.0},
            'hasEntry': true,
          },
          {
            'customer': {'id': 'c2', 'name': 'Two', 'uniqueNumber': '2'},
            'entry': null,
            'hasEntry': false,
          },
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> getCustomers() async => [
        {'id': 'c1', 'uniqueNumber': '1', 'hasTodayEntry': true, 'todayLiters': 2.5, 'todayPrice': 60.0, 'todayTotal': 150.0},
        {'id': 'c2', 'uniqueNumber': '2', 'hasTodayEntry': false},
      ];

  @override
  Future<Map<String, dynamic>> getSettings() async => {};

  @override
  Future<Map<String, dynamic>> getProfile() async => {};

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(String customerId,
          {required int year, required int month}) async =>
      {
        'daysInMonth': 30,
        'entries': [
          {'entryDate': '$year-${month.toString().padLeft(2, '0')}-01', 'liters': 2.0, 'price': 50.0, 'total': 100.0},
        ],
        'entriesCount': 1,
        'totalLiters': 2.0,
        'totalAmount': 100.0,
      };

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary(
          {required String customerId, required int year, required int month}) async =>
      {};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // offline saves buzz the phone
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('mergeEntry follows the server: add sums, replace sets, new price wins, total rounded', () {
    final old = {'liters': 2.5, 'price': 60.0, 'total': 150.0};
    expect(ApiService.mergeEntry(old, {'liters': 1.25, 'price': 62, 'mode': 'add'}),
        containsPair('total', 232.5));
    expect(ApiService.mergeEntry(old, {'liters': 1.25, 'price': 62, 'mode': 'add'})['liters'], 3.75);
    expect(ApiService.mergeEntry(old, {'liters': 1.25, 'price': 62, 'mode': 'replace'})['total'], 77.5);
    expect(ApiService.mergeEntry(null, {'liters': 1.25, 'price': 60, 'mode': 'add'})['liters'], 1.25);
    expect(ApiService.mergeEntry(old, {'liters': 2, 'price': 0, 'mode': 'replace'})['total'], 0.0);
    // 1.15 x 33.33 = 38.3295 -> 38.33 (float math alone gives 38.32)
    expect(ApiService.mergeEntry(null, {'liters': 1.15, 'price': 33.33})['total'], 38.33);
  });

  test('a saved entry shows at once in the day list, totals and customer list, and stays over older server data', () async {
    final api = _OfflineApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    final c = appContainer.read(dashboardProvider.notifier);
    DashboardState s() => appContainer.read(dashboardProvider);
    await c.load();

    expect(await c.saveCustomerMilkEntry('c2', 2.0, 60.0, mode: 'replace'), isTrue);
    Map entryOf(String id) => s().dailyCustomerItems
        .firstWhere((i) => (i['customer'] as Map)['id'] == id)['entry'] as Map;
    expect(entryOf('c2')['total'], 120.0);
    expect(s().todayLiters, 12.0);
    expect(s().todayTotalAmount, 720.0);
    expect(s().todayEntriesDone, 2);
    expect(s().todayMissingCount, 0);
    expect(s().customers.firstWhere((x) => x['id'] == 'c2')['todayLiters'], 2.0);

    // Second visit, "Add more": the dialog reads 2.5 + 1 = 3.5 L right away.
    await c.saveCustomerMilkEntry('c1', 1.0, 60.0, mode: 'add');
    expect(entryOf('c1')['liters'], 3.5);
    expect(entryOf('c1')['total'], 210.0);
    expect(s().todayLiters, 13.0);
    expect(s().todayEntriesDone, 2);

    // A server reply without the queued entries must not hide them.
    await c.loadTodaySummary();
    await c.loadCustomers();
    expect(entryOf('c1')['liters'], 3.5);
    expect(s().todayTotalAmount, 780.0); // 600 + 120 (Two) + 60 (One: 150 -> 210)
    expect(s().customers.firstWhere((x) => x['id'] == 'c1')['todayTotal'], 210.0);
  });

  test('month calendar shows a queued entry and shifts the month totals', () async {
    final api = _OfflineApi();
    final now = DateTime.now();
    await api.queueMilkEntry('c1', date: DateTime(now.year, now.month, 1), liters: 1.5, price: 50, mode: 'add');
    await api.queueMilkEntry('c1', date: DateTime(now.year, now.month, 2), liters: 3, price: 50, mode: 'replace');
    await api.queueMilkEntry('c2', date: DateTime(now.year, now.month, 2), liters: 9, price: 50, mode: 'replace');

    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    final p = monthlyEntriesProvider({'id': 'c1', 'name': 'One'});
    appContainer.listen(p, (_, _) {});
    await appContainer.read(p.notifier).ready;
    final m = appContainer.read(p);

    expect(m.entryForDay(1)?['liters'], 3.5);
    expect(m.entryForDay(2)?['total'], 150.0);
    expect(m.totalLiters, 6.5);
    expect(m.totalAmount, 325.0);
    expect(m.entriesCount, 2);
    expect(api.queuedEntries(date: _ymd(DateTime(now.year, now.month, 2))).length, 2);
  });
}
