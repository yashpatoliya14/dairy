import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/entries/state/monthly_entries_notifier.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/entries/screens/monthly_entries_screen.dart';

import 'test_scope.dart';

class MockApiService extends ApiService {
  MockApiService() : super(baseUrl: 'http://localhost:3000');

  final Map<String, Map<String, dynamic>> mockMonthData = {};
  final List<Map<String, dynamic>> addedEntries = [];
  final List<String> deletedEntryIds = [];

  @override
  bool get hasSession => true;

  @override
  Future<Map<String, dynamic>> getProfile() async {
    return {
      'dairyName': 'Gokul Dairy',
      'name': 'Haresh Sambad',
      'phone': '+91 9104152524',
    };
  }

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(
    String customerId, {
    required int year,
    required int month,
  }) async {
    final key = '$customerId-$year-$month';
    if (mockMonthData.containsKey(key)) {
      return mockMonthData[key]!;
    }
    final daysInMonth = DateTime(year, month + 1, 0).day;
    return {
      'year': year,
      'month': month,
      'daysInMonth': daysInMonth,
      'entriesCount': 0,
      'totalLiters': 0.0,
      'totalAmount': 0.0,
      'entries': [],
    };
  }

  @override
  Future<Map<String, dynamic>> addMilkEntry(
    String customerId, {
    required DateTime date,
    required double liters,
    required double price,
    String? mode,
  }) async {
    final entry = {
      'id': 'entry_${addedEntries.length + 1}',
      'customerId': customerId,
      'entryDate':
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      'liters': liters,
      'price': price,
      'total': liters * price,
    };
    addedEntries.add(entry);
    return entry;
  }

  @override
  Future<Map<String, dynamic>> deleteMilkEntry(String customerId, String entryId) async {
    deletedEntryIds.add(entryId);
    return {'success': true};
  }

  @override
  Future<List<Map<String, dynamic>>> getCustomers() async => [];

  @override
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async => {};

  @override
  Future<Map<String, dynamic>?> getPaymentEntry({
    required String customerId,
    required int year,
    required int month,
  }) async => null;
}

void main() {
  group('MonthlyEntriesNotifier Tests', () {
    late MockApiService mockApi;
    late MonthlyEntriesNotifier controller;
    late MonthlyEntriesState Function() s;

    /// Opens [customer]'s month on [api] the way the screen does, and waits for the first load.
    Future<void> open(ApiService api, Map<String, dynamic> customer) async {
      resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
      final p = monthlyEntriesProvider(customer);
      appContainer.listen(p, (_, _) {}); // an open screen keeps it alive
      controller = appContainer.read(p.notifier);
      s = () => appContainer.read(p);
      await controller.ready;
    }

    setUp(() {
      mockApi = MockApiService();
    });

    test('Month navigation and year rollover', () async {
      await open(mockApi, {'id': 'c1'});
      controller.setMonthYear(2026, 1);

      controller.previousMonth();
      expect(s().selectedYear, 2025);
      expect(s().selectedMonth, 12);

      controller.nextMonth();
      expect(s().selectedYear, 2026);
      expect(s().selectedMonth, 1);
    });

    test('Load month data and populate statistics', () async {
      mockApi.mockMonthData['c1-2026-11'] = {
        'year': 2026,
        'month': 11,
        'daysInMonth': 30,
        'entriesCount': 2,
        'totalLiters': 3.5,
        'totalAmount': 210.0,
        'entries': [
          {
            'id': 'e1',
            'entryDate': '2026-11-01',
            'liters': 2.0,
            'price': 60.0,
            'total': 120.0,
          },
          {
            'id': 'e2',
            'entryDate': '2026-11-02',
            'liters': 1.5,
            'price': 60.0,
            'total': 90.0,
          },
        ],
      };

      await open(mockApi, {'id': 'c1', 'name': 'Haresh Bhai'});
      controller.setMonthYear(2026, 11);
      await controller.loadMonth();

      expect(s().daysInMonth, 30);
      expect(s().entriesCount, 2);
      expect(s().missingDays, 28);
      expect(s().totalLiters, 3.5);
      expect(s().totalAmount, 210.0);

      // Verify specific day lookup
      final day1 = s().entryForDay(1);
      expect(day1, isNotNull);
      expect(day1!['liters'], 2.0);

      final day3 = s().entryForDay(3);
      expect(day3, isNull);
    });

    test('Zero quantity explicitly recorded vs missing entry', () async {
      mockApi.mockMonthData['c1-2026-11'] = {
        'year': 2026,
        'month': 11,
        'daysInMonth': 30,
        'entriesCount': 1,
        'totalLiters': 0.0,
        'totalAmount': 0.0,
        'entries': [
          {
            'id': 'e0',
            'entryDate': '2026-11-03',
            'liters': 0.0,
            'price': 60.0,
            'total': 0.0,
          },
        ],
      };

      await open(mockApi, {'id': 'c1', 'name': 'Haresh Bhai'});
      controller.setMonthYear(2026, 11);
      await controller.loadMonth();

      // Day 3 has entry with liters == 0 (explicit zero)
      final day3 = s().entryForDay(3);
      expect(day3, isNotNull);
      expect(day3!['liters'], 0.0);

      // Day 4 has no entry recorded (missing)
      final day4 = s().entryForDay(4);
      expect(day4, isNull);
    });

    test('Undo behavior: newly created entry is deleted', () async {
      await open(mockApi, {
        'id': 'c1',
        'name': 'Haresh Bhai',
        'price': 60.0,
      });
      controller.setMonthYear(2026, 11);

      // Save a new entry for day 5
      final saved = await controller.saveEntry(day: 5, liters: 2.5, price: 60.0);
      expect(saved, isTrue);
      expect(s().undoStack.length, 1);
      expect(s().undoStack.first.wasNew, isTrue);
      expect(mockApi.addedEntries.length, 1);

      // Undo the entry
      final undone = await controller.undo();
      expect(undone, isTrue);
      expect(s().undoStack.isEmpty, isTrue);
      expect(mockApi.deletedEntryIds.length, 1);
    });

    test('Undo behavior: edited entry restores previous values', () async {
      mockApi.mockMonthData['c1-2026-11'] = {
        'year': 2026,
        'month': 11,
        'daysInMonth': 30,
        'entriesCount': 1,
        'totalLiters': 2.0,
        'totalAmount': 120.0,
        'entries': [
          {
            'id': 'e1',
            'entryDate': '2026-11-01',
            'liters': 2.0,
            'price': 60.0,
            'total': 120.0,
          },
        ],
      };

      await open(mockApi, {'id': 'c1', 'name': 'Haresh Bhai'});
      controller.setMonthYear(2026, 11);
      await controller.loadMonth();

      // Edit day 1 from 2.0 to 3.0 liters
      final saved = await controller.saveEntry(day: 1, liters: 3.0, price: 60.0);
      expect(saved, isTrue);
      expect(s().undoStack.first.wasNew, isFalse);
      expect(s().undoStack.first.previousLiters, 2.0);

      // Undo the edit
      final undone = await controller.undo();
      expect(undone, isTrue);
      // Verify mockApi was called to restore day 1 with 2.0 liters
      expect(mockApi.addedEntries.last['liters'], 2.0);
    });

    test('Delivery metrics: active days, off days, rate, average', () async {
      mockApi.mockMonthData['c1-2026-11'] = {
        'year': 2026,
        'month': 11,
        'daysInMonth': 30,
        'entriesCount': 3,
        'totalLiters': 5.0,
        'totalAmount': 300.0,
        'entries': [
          {'id': 'e1', 'entryDate': '2026-11-01', 'liters': 2.5, 'price': 60.0, 'total': 150.0},
          {'id': 'e2', 'entryDate': '2026-11-02', 'liters': 2.5, 'price': 60.0, 'total': 150.0},
          {'id': 'e3', 'entryDate': '2026-11-03', 'liters': 0.0, 'price': 60.0, 'total': 0.0},
        ],
      };

      await open(mockApi, {
        'id': 'c1',
        'customerNumber': '101',
        'name': 'Haresh Bhai',
        'defaultLiters': 2.0,
        'defaultPrice': 60.0,
      });
      controller.setMonthYear(2026, 11);
      await controller.loadMonth();

      expect(s().activeDeliveryDays, 2);
      expect(s().zeroDeliveryDays, 1);
      expect(s().effectiveRate, 60.0);
      expect(s().billTotalAmount, 300.0);
      expect(s().averageDailyLiters, 2.5);
    });

    test('Calculates bill as exact sum of entries instead of multiplying average per liter', () async {
      final mock = MockApiService();
      // Customer has default price of 60
      await open(mock, {
        'id': 'c3',
        'customerNumber': '3',
        'name': 'Harish Sambad',
        'price': 60.0,
        'liters': 2.0,
      });

      // Server returns entries with specific daily rates
      mock.mockMonthData['c3-2026-11'] = {
        'year': 2026,
        'month': 11,
        'daysInMonth': 30,
        'entriesCount': 2,
        'totalLiters': 3.0,
        'totalAmount': 62.0,
        'entries': [
          {'id': 'e1', 'entryDate': '2026-11-01', 'liters': 2.0, 'price': 20.0, 'total': 40.0},
          {'id': 'e2', 'entryDate': '2026-11-02', 'liters': 1.0, 'price': 22.0, 'total': 22.0},
        ],
      };

      controller.setMonthYear(2026, 11);
      await controller.loadMonth();

      // Bill total must strictly be the exact sum of daily entry totals (40.0 + 22.0 = 62.0)
      // Never calculated from average per liter or arbitrary multiplication
      expect(s().billTotalAmount, 62.0);
    });

    testWidgets('MonthlyEntriesScreen shows the bill first, then balance and the month calendar', (tester) async {
      final now = DateTime.now();
      final monthData = {
        'year': now.year,
        'month': now.month,
        'daysInMonth': DateTime(now.year, now.month + 1, 0).day,
        'entriesCount': 2,
        'totalLiters': 4.0,
        'totalAmount': 240.0,
        'entries': [
          {
            'id': 'e1',
            'entryDate': '${now.year}-${now.month.toString().padLeft(2, '0')}-01',
            'liters': 2.0,
            'price': 60.0,
            'total': 120.0,
          },
          {
            'id': 'e2',
            'entryDate': '${now.year}-${now.month.toString().padLeft(2, '0')}-02',
            'liters': 2.0,
            'price': 60.0,
            'total': 120.0,
          },
        ],
      };
      mockApi.mockMonthData['c1-${now.year}-${now.month}'] = monthData;
      mockApi.mockMonthData['c1-2026-11'] = monthData;

      resetAppContainer(overrides: [apiProvider.overrideWithValue(mockApi)]);
      await tester.pumpWidget(withProviders(MaterialApp(
        home: MonthlyEntriesScreen(
          api: mockApi,
          customer: {
            'id': 'c1',
            'customerNumber': '101',
            'name': 'Haresh Bhai',
            'defaultLiters': 2.0,
            'defaultPrice': 60.0,
          },
        ),
      )));
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // 1. FIRST: bill card — four boxes + WhatsApp only (no dairy header, copy or payment buttons)
      expect(find.text('Gokul Dairy'), findsNothing);
      expect(find.text('Copy Bill'), findsNothing);
      expect(find.text('WhatsApp'), findsOneWidget);
      expect(find.text('Send PDF'), findsOneWidget);
      expect(find.text('Total Liters'), findsOneWidget);
      expect(find.text('4.00 L'), findsOneWidget);
      expect(find.text('Rate per Liter'), findsOneWidget);
      expect(find.text('Delivery Days'), findsOneWidget);
      expect(find.text('Total Amount'), findsOneWidget);

      // 2. THEN: balance overview
      expect(find.text('Balance Overview'), findsOneWidget);

      // 3. THEN: month calendar instead of row-by-row table
      expect(find.text('SUN'), findsOneWidget);
      expect(find.text('SAT'), findsOneWidget);
      expect(find.text('2.0L'), findsNWidgets(2)); // days 1 and 2
      expect(find.text('DATE / DAY'), findsNothing);
    });
  });

  group('Monthly Entry Translations Tests', () {
    test('Translates month names and table headers into Gujarati', () {
      expect(T.t('Monthly Milk Entry Table', language: 'gu'), 'માસિક દૂધ એન્ટ્રી ટેબલ');
      expect(T.t('January', language: 'gu'), 'જાન્યુઆરી');
      expect(T.t('November', language: 'gu'), 'નવેમ્બર');
      expect(T.t('December', language: 'gu'), 'ડિસેમ્બર');
      expect(T.t('Undo', language: 'gu'), 'પૂર્વવત્ કરો');
      expect(T.t('Select month', language: 'gu'), 'મહિનો પસંદ કરો');
      expect(T.t('Previous month', language: 'gu'), 'પાછલો મહિનો');
      expect(T.t('Next month', language: 'gu'), 'આગલો મહિનો');
      expect(T.t('Total Milk', language: 'gu'), 'કુલ દૂધ');
      expect(T.t('Entries', language: 'gu'), 'એન્ટ્રીઓ');
      expect(T.t('Missing', language: 'gu'), 'બાકી દિવસો');
      expect(T.t('Days', language: 'gu'), 'દિવસો');
    });

    test('Translates into Hindi', () {
      expect(T.t('Monthly Milk Entry Table', language: 'hi'), 'मासिक दूध प्रविष्टि तालिका');
      expect(T.t('January', language: 'hi'), 'जनवरी');
      expect(T.t('Undo', language: 'hi'), 'पूर्ववत करें');
      expect(T.t('Previous month', language: 'hi'), 'पिछला महीना');
      expect(T.t('Next month', language: 'hi'), 'अगला महीना');
    });
  });
}
