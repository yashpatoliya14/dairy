// ignore_for_file: invalid_use_of_visible_for_testing_member
// Speed baseline for the refactor: times the heaviest screens with 500 customers.
// Run: flutter test test_perf/perf_baseline_test.dart
// Numbers are build + layout + paint time in the test engine (debug mode, no GPU), so compare them
// only with another run of this same file, never with a phone.
import 'dart:io';

import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/app/home_shell.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/test_theme.dart';
import '../test/test_scope.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/ui/app_nav.dart';

const _count = 500;

class _BigApi extends ApiService {
  _BigApi() : super(baseUrl: 'http://localhost:3000');

  static final _customers = [
    for (var i = 1; i <= _count; i++)
      {
        'id': 'c$i',
        'name': 'Customer ${i.isEven ? 'Rameshbhai' : 'Sureshbhai'} $i',
        'uniqueNumber': '$i',
        'defaultLiters': 2.0,
        'defaultPrice': 60.0,
        'liters': 2.0,
        'price': 60.0,
        'phoneNumber': '+9198765${(43210 + i) % 100000}'.padRight(13, '0'),
        'hasTodayEntry': i.isOdd,
        'todayLiters': i.isOdd ? 2.0 : null,
        'netBalanceDue': i % 3 == 0 ? 1200.0 : 0,
        'netAdvance': i % 5 == 0 ? 100.0 : 0,
        'thisMonthBill': 3600.0,
      },
  ];

  @override
  bool get hasSession => true;

  @override
  Future<Map<String, dynamic>> getBootstrapData({String? date}) async => {
        'profile': {'dairyName': 'Shree Dairy', 'name': 'Haresh'},
        'settings': {
          'defaultLiters': 2.0,
          'defaultPrice': 60.0,
          'plan': {'status': 'active', 'tier': 'custom', 'customers': 1000, 'quota': 1000, 'used': 10, 'left': 990},
        },
        'customers': _customers,
        'todaySummary': await getDailySummary(date: date),
      };

  @override
  Future<Map<String, dynamic>> getDailySummary({String? date, bool showLoader = false}) async => {
        'date': date ?? '2026-12-12',
        'summary': {
          'totalLiters': 500.0,
          'totalAmount': 30000.0,
          'totalCustomers': _count,
          'completedEntriesCount': _count ~/ 2,
          'missingEntriesCount': _count ~/ 2,
          'sentCount': 0,
          'notSentCount': _count,
        },
        'customers': [
          for (final c in _customers)
            {
              'customer': c,
              'entry': c['hasTodayEntry'] == true
                  ? {'id': 'e${c['id']}', 'liters': 2.0, 'price': 60.0, 'total': 120.0}
                  : null,
              'hasEntry': c['hasTodayEntry'],
              'messageLog': {'status': 'not_sent'},
            },
        ],
      };

  @override
  Future<List<Map<String, dynamic>>> getCustomers() async => _customers;

  @override
  Future<Map<String, dynamic>> getSettings() async => {'defaultLiters': 2.0, 'defaultPrice': 60.0};

  @override
  Future<Map<String, dynamic>> getProfile() async => {'dairyName': 'Shree Dairy', 'name': 'Haresh'};

  @override
  Future<void> prefetchMonthBundle({int? year, int? month}) async {}

  @override
  Future<List<Map<String, dynamic>>> getMonthlyBillsSummary({int? year, int? month}) async => [];
}

// Widget rebuilds counted by the framework (debug mode). Unlike time, this does not depend on how
// busy the machine is, so it shows whether a change really saved work.
var _builds = 0;

/// Median milliseconds of [run] over [times] runs; [builds] gets the median rebuild count.
Future<double> _median(int times, Future<void> Function() run, {required String label, required Map<String, int> builds}) async {
  final ms = <double>[];
  final counts = <int>[];
  for (var i = 0; i < times; i++) {
    _builds = 0;
    final sw = Stopwatch()..start();
    await run();
    ms.add(sw.elapsedMicroseconds / 1000);
    counts.add(_builds);
  }
  ms.sort();
  counts.sort();
  builds[label] = counts[counts.length ~/ 2];
  return ms[ms.length ~/ 2];
}

Future<void> _frames(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final results = <String, double>{};
  final builds = <String, int>{};

  setUp(() {
    resetAppContainer();
    SharedPreferences.setMockInitialValues({});
  });

  tearDownAll(() {
    final lines = [
      'Speed baseline, $_count customers (median ms, test engine):',
      for (final e in results.entries)
        '  ${e.key.padRight(34)} ${e.value.toStringAsFixed(1).padLeft(8)} ms ${'${builds[e.key]}'.padLeft(7)} builds',
    ];
    // ignore: avoid_print
    print(lines.join('\n'));
    File('build/perf_baseline.txt').writeAsStringSync('${lines.join('\n')}\n');
  });

  testWidgets('speed baseline', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    debugOnRebuildDirtyWidget = (_, _) => _builds++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);

    final api = _BigApi();
    resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
    results['open app (dashboard)'] = await _median(1, label: 'open app (dashboard)', builds: builds, () async {
      await tester.pumpWidget(withProviders(MaterialApp(navigatorKey: navigatorKey, theme: testAppTheme(), home: Dashboard(api: api))));
      await _frames(tester);
    });

    Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

    results['switch to Customers tab'] = await _median(3, label: 'switch to Customers tab', builds: builds, () async {
      await tester.tap(tab('Home'));
      await _frames(tester, 3);
      await tester.tap(tab('Customers'));
      await tester.pump();
    });
    await _frames(tester);

    final search = find.byType(TextField).first;
    results['type one letter in search'] = await _median(5, label: 'type one letter in search', builds: builds, () async {
      await tester.enterText(search, 'Ramesh');
      await tester.pump();
      await tester.enterText(search, '');
      await tester.pump();
    });

    final list = find.byType(Scrollable).first;
    results['scroll customer list (1 fling)'] = await _median(5, label: 'scroll customer list (1 fling)', builds: builds, () async {
      await tester.fling(list, const Offset(0, -1500), 3000);
      await _frames(tester, 4);
    });

    results['switch to Messages tab'] = await _median(3, label: 'switch to Messages tab', builds: builds, () async {
      await tester.tap(tab('Home'));
      await _frames(tester, 3);
      await tester.tap(tab('Messages'));
      await tester.pump();
    });
    await _frames(tester);

    results['switch to Home tab'] = await _median(3, label: 'switch to Home tab', builds: builds, () async {
      await tester.tap(tab('Customers'));
      await _frames(tester, 3);
      await tester.tap(tab('Home'));
      await tester.pump();
    });
    await _frames(tester);
  });
}
