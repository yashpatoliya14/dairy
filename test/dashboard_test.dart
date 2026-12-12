import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/entries/widgets/milk_entry_dialog.dart';
import 'test_scope.dart';

class _FakeApiService extends ApiService {
  _FakeApiService() : super(baseUrl: 'http://localhost:3000');

  String? lastDateRequested;
  final modes = <String?>[];
  Map<String, dynamic> fakeSummary = {
    'date': '2026-10-26',
    'dairyName': 'Test Dairy',
    'summary': {
      'totalLiters': 85.5,
      'totalAmount': 5130.0,
      'totalCustomers': 10,
      'completedEntriesCount': 7,
      'missingEntriesCount': 3,
      'sentCount': 6,
      'openedCount': 1,
      'pendingCount': 0,
      'failedCount': 0,
      'notSentCount': 3,
    },
    'customers': [
      {
        'customer': {
          'id': 'c1',
          'name': 'Customer One',
          'uniqueNumber': '1',
          'defaultLiters': 2.0,
          'defaultPrice': 60.0,
        },
        'entry': {
          'id': 'e1',
          'liters': 2.5,
          'price': 60.0,
          'total': 150.0,
        },
        'hasEntry': true,
        'messageLog': {'status': 'sent'},
      },
      {
        'customer': {
          'id': 'c2',
          'name': 'Customer Two',
          'uniqueNumber': '2',
          'defaultLiters': 1.5,
          'defaultPrice': 60.0,
        },
        'entry': null,
        'hasEntry': false,
        'messageLog': {'status': 'not_sent'},
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> getDailySummary({String? date, bool showLoader = false}) async {
    lastDateRequested = date;
    return fakeSummary;
  }

  @override
  Future<List<Map<String, dynamic>>> getCustomers() async {
    return [
      {'id': 'c1', 'name': 'Customer One', 'uniqueNumber': '1'},
      {'id': 'c2', 'name': 'Customer Two', 'uniqueNumber': '2'},
    ];
  }

  @override
  Future<Map<String, dynamic>> getSettings() async {
    return {'defaultLiters': 1.5, 'defaultPrice': 60.0};
  }

  @override
  Future<Map<String, dynamic>> getProfile() async {
    return {'dairyName': 'Test Dairy Farm', 'name': 'Owner Name'};
  }

  @override
  Future<void> queueMilkEntry(
    String customerId, {
    required DateTime date,
    required double liters,
    required double price,
    String? mode,
  }) async {
    modes.add(mode);
  }
}

/// The app's dashboard notifier, wired to [api].
DashboardNotifier _dashboard(ApiService api) {
  resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
  return appContainer.read(dashboardProvider.notifier);
}

DashboardState get _state => appContainer.read(dashboardProvider);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('DashboardNotifier Tests', () {
    test('Initial loading populates summary and customer stats correctly', () async {
      final fakeApi = _FakeApiService();
      final controller = _dashboard(fakeApi);
      await controller.load();

      expect(_state.dairyName, 'Test Dairy Farm');
      expect(_state.ownerName, 'Owner Name');
      expect(_state.todayLiters, 85.5);
      expect(_state.todayTotalAmount, 5130.0);
      expect(_state.todayEntriesDone, 7);
      expect(_state.todayMissingCount, 3);
      expect(_state.todayTotalCustomers, 10);
      expect(_state.todaySentCount, 6);
      expect(_state.dailyCustomerItems.length, 2);
    });

    test('Date navigation updates selectedDate and fetches summary for that date', () async {
      final fakeApi = _FakeApiService();
      final controller = _dashboard(fakeApi);
      await controller.load();

      final today = DateTime.now();
      expect(_state.isSelectedDateToday, isTrue);

      await controller.previousDay();
      final yesterday = today.subtract(const Duration(days: 1));
      expect(_state.selectedDate.day, yesterday.day);
      expect(_state.isSelectedDateToday, isFalse);

      await controller.nextDay();
      expect(_state.selectedDate.day, today.day);

      final specificDate = DateTime(2026, 5, 15);
      await controller.setSelectedDate(specificDate);
      expect(_state.formattedSelectedDate, '2026-05-15');
      expect(fakeApi.lastDateRequested, '2026-05-15');

      await controller.goToToday();
      expect(_state.isSelectedDateToday, isTrue);
    });

    test('Saving milk entry reloads summary and customers', () async {
      final fakeApi = _FakeApiService();
      final controller = _dashboard(fakeApi);
      await controller.load();

      final saved = await controller.saveCustomerMilkEntry('c2', 2.0, 60.0);
      expect(saved, isTrue);
    });
  });
  testWidgets('first entry of the day saves as replace, so a retry or a 2nd phone cannot double it', (tester) async {
    Get.put(AppLanguageController());
    addTearDown(Get.reset);
    final fakeApi = _FakeApiService();
    _dashboard(fakeApi);
    await tester.pumpWidget(withProviders(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showMilkEntryDialog(
              context,
              customerId: 'c2',
              name: 'Customer Two',
              number: '2',
              defaultLiters: 1.5,
              defaultPrice: 60,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(fakeApi.modes, ['replace']);
  });
}
