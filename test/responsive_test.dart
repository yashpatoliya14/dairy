import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/app/home_shell.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/features/entries/screens/monthly_entries_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_theme.dart';
import 'test_scope.dart';
import 'package:dairy/ui/app_nav.dart';

/// Renders the main screens on a small phone with large system text and fails on any overflow.
class _FakeApi extends ApiService {
  _FakeApi() : super(baseUrl: 'http://localhost:3000');

  static const longName = 'Rameshbhai Jayantilal Patoliya Sambad Gokuldham';

  static final _customers = [
    for (var i = 1; i <= 6; i++)
      {
        'id': 'c$i',
        'name': i.isEven ? longName : 'Customer $i',
        'uniqueNumber': '${i * 111}',
        'defaultLiters': 12.5,
        'defaultPrice': 72.0,
        'liters': 12.5,
        'price': 72.0,
        'phoneNumber': '+919876543210',
        'hasTodayEntry': i.isOdd,
        'todayLiters': i.isOdd ? 12.5 : null,
        'netBalanceDue': 123456.75,
        'netAdvance': 0,
        'balanceStatus': 'due',
        'thisMonthBill': 27000.0,
      },
  ];

  @override
  bool get hasSession => true;

  @override
  Future<Map<String, dynamic>> getBootstrapData({String? date}) async => {
        'profile': {'dairyName': 'Shree Gokuldham Milk Dairy Farm', 'name': _FakeApi.longName},
        'settings': {
          'defaultLiters': 12.5,
          'defaultPrice': 72.0,
          'plan': {
            'status': 'active',
            'tier': 'custom',
            'customers': 450,
            'features': {'monthly': true, 'biweekly': true, 'weekly': true, 'daily': false, 'qr': true},
            'quota': 1800,
            'used': 1234,
            'price': 1234.5,
            'periodMonths': 12,
            'renewsAt': '2027-11-30T00:00:00.000Z',
          },
        },
        'customers': _customers,
        'todaySummary': await getDailySummary(date: date),
      };

  @override
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) async =>
      {'periodPrice': 148140, 'price': 12345, 'periodSavings': 29628, 'quota': 1800};

  @override
  Future<Map<String, dynamic>> getDailySummary({String? date, bool showLoader = false}) async => {
        'date': date ?? '2026-11-30',
        'summary': {
          'totalLiters': 12345.5,
          'totalAmount': 888888.88,
          'totalCustomers': 6,
          'completedEntriesCount': 3,
          'missingEntriesCount': 3,
          'sentCount': 3,
          'notSentCount': 3,
        },
        'customers': [
          for (final c in _customers)
            {
              'customer': c,
              'entry': c['hasTodayEntry'] == true
                  ? {'id': 'e${c['id']}', 'liters': 12.5, 'price': 72.0, 'total': 900.0}
                  : null,
              'hasEntry': c['hasTodayEntry'],
              'messageLog': {'status': 'not_sent'},
            },
        ],
      };

  int customerLoads = 0;
  @override
  Future<List<Map<String, dynamic>>> getCustomers() async {
    customerLoads++;
    return _customers;
  }

  @override
  Future<Map<String, dynamic>> getSettings() async => {'defaultLiters': 12.5, 'defaultPrice': 72.0};

  @override
  Future<Map<String, dynamic>> getProfile() async => {'dairyName': 'Shree Gokuldham Milk Dairy Farm', 'name': longName};

  @override
  Future<void> prefetchMonthBundle({int? year, int? month}) async {}

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(String customerId, {required int year, required int month}) async => {
        'year': year,
        'month': month,
        'daysInMonth': DateTime(year, month + 1, 0).day,
        'entriesCount': 2,
        'totalLiters': 25.0,
        'totalAmount': 1800.0,
        'entries': [
          {'id': 'e1', 'entryDate': '$year-${'$month'.padLeft(2, '0')}-01', 'liters': 12.5, 'price': 72.0, 'total': 900.0},
          {'id': 'e2', 'entryDate': '$year-${'$month'.padLeft(2, '0')}-02', 'liters': 12.5, 'price': 72.0, 'total': 900.0},
        ],
      };

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({required String customerId, required int year, required int month}) async => {
        'netBalanceDue': 123456.75,
        'pastMonthsDue': 99999.0,
        'thisMonthBill': 1800.0,
      };

  @override
  Future<Map<String, dynamic>?> getPaymentEntry({required String customerId, required int year, required int month}) async => null;

  @override
  Future<List<Map<String, dynamic>>> getMonthlyBillsSummary({int? year, int? month}) async => [];
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // Smallest common Android width, with the largest text scale the app allows.
  void smallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(320 * 3, 568 * 3);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  // Real glyph widths: the default test font draws every character as a full square.
  // Noto Sans is a little wider than Android's Roboto, so passing here is conservative.
  setUpAll(() async {
    final loader = FontLoader('Roboto')
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    await loader.load();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('dashboard tabs fit a 320dp phone at 1.3x text', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);

    for (final tab in ['Customers', 'Messages', 'Settings', 'Home']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
      await _settle(tester);
    }
  });

  testWidgets('back in the app after a while: the open Customers tab reloads its list', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Customers')));
    await _settle(tester);
    final before = api.customerLoads;
    ResumeRefresh.appResumed(const Duration(minutes: 3));
    await _settle(tester);
    expect(api.customerLoads, before + 1);
    ResumeRefresh.appResumed(const Duration(seconds: 3)); // quick look elsewhere: no reload
    await _settle(tester);
    expect(api.customerLoads, before + 1);
  });

  testWidgets('tabs are built when first opened, and an open tab switches language', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    addTearDown(() => T.current = 'en');
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);
    // Messages and Customers are not built until the user opens them.
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Customers')));
    await _settle(tester);
    expect(find.text('Search by name or customer number'), findsOneWidget);

    await appContainer.read(languageProvider.notifier).setLanguage('hi');
    await _settle(tester);
    expect(find.text(T.t('Search by name or customer number', language: 'hi')), findsOneWidget);
    expect(find.text('Search by name or customer number'), findsNothing);
  });

  testWidgets('bottom bar labels stay on one line on a 320dp phone at 1.3x text, in Gujarati too', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    addTearDown(() => T.current = 'en');
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);
    for (final language in ['en', 'gu', 'hi']) {
      await appContainer.read(languageProvider.notifier).setLanguage(language);
      await _settle(tester);
      for (final label in ['Home', 'Customers', 'Messages', 'Settings']) {
        final text = find.descendant(of: find.byType(NavigationBar), matching: find.text(T.t(label, language: language)));
        final style = tester.widget<Text>(text).style!;
        // One line is about font size x 1.3 text scale x line height; two lines would be double.
        expect(tester.getSize(text).height, lessThan(style.fontSize! * 1.3 * 1.8), reason: '$language $label');
        expect(tester.getSize(text).width, lessThanOrEqualTo(320 / 5), reason: '$language $label');
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back on another tab goes Home first; Back on Home asks before leaving', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    final platformCalls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call.method);
      return null;
    });
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);
    // The user's case: on the Customers tab.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Customers')));
    await _settle(tester);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 1);

    await tester.binding.handlePopRoute(); // phone Back button: to Home, no dialog
    await tester.pumpAndSettle();
    expect(find.text('Exit Dairy Desk?'), findsNothing);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);

    await tester.binding.handlePopRoute(); // Back on Home asks
    await tester.pumpAndSettle();
    expect(find.text('Exit Dairy Desk?'), findsOneWidget);
    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('Exit Dairy Desk?'), findsNothing);
    expect(platformCalls, isNot(contains('SystemNavigator.pop')));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exit'));
    await tester.pumpAndSettle();
    expect(platformCalls, contains('SystemNavigator.pop'));
  });

  testWidgets('Settings > Change plan opens a full plans screen on a 320dp phone', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
    await _settle(tester);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings')));
    await _settle(tester);

    final change = find.text('Change plan');
    await tester.scrollUntilVisible(change, 300, scrollable: find.byType(Scrollable).first);
    // The nav bar may cover it at this size; press the button itself.
    tester.widget<InkWell>(find.ancestor(of: change, matching: find.byType(InkWell)).first).onTap!();
    await _settle(tester);

    expect(find.widgetWithText(AppBar, 'Choose a plan'), findsOneWidget);
    expect(find.text('Pay now · ₹1,48,140'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Current plan'), 300,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Current plan'), findsOneWidget); // the custom card, opened with its options
  });

  testWidgets('monthly bill screen fits a 320dp phone at 1.3x text', (tester) async {
    smallPhone(tester);
    final api = _FakeApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    await tester.pumpWidget(withProviders(MaterialApp(
      home: MonthlyEntriesScreen(
        api: api,
        customer: {
          'id': 'c1',
          'customerNumber': '101',
          'name': _FakeApi.longName,
          'defaultLiters': 12.5,
          'defaultPrice': 72.0,
        },
      ),
    )));
    await _settle(tester);
  });
}
