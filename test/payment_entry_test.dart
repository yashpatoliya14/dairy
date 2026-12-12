import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/entries/state/monthly_entries_notifier.dart';
import 'package:dairy/core/api/api_service.dart';

class MockApiService extends ApiService {
  MockApiService() : super(baseUrl: 'https://test.local');

  @override
  bool get hasSession => false;

  @override
  Future<Map<String, dynamic>> getMilkEntriesForMonth(
    String customerId, {
    required int year,
    required int month,
  }) async {
    return {
      'daysInMonth': 30,
      'totalLiters': 60.0,
      'totalAmount': 3600.0,
      'entriesCount': 30,
      'entries': <Map<String, dynamic>>[],
    };
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Payment Entry Tests', () {
    late ApiService api;
    late MonthlyEntriesNotifier controller;
    late MonthlyEntriesState Function() s;

    /// [customer]'s month notifier, kept alive like an open screen, after its first load.
    Future<(MonthlyEntriesNotifier, MonthlyEntriesState Function())> open(
        Map<String, dynamic> customer) async {
      final p = monthlyEntriesProvider(customer);
      appContainer.listen(p, (_, _) {});
      final n = appContainer.read(p.notifier);
      await n.ready;
      return (n, () => appContainer.read(p));
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      api = MockApiService();
      resetAppContainer(overrides: [apiProvider.overrideWithValue(api)]);
      (controller, s) = await open({
        'id': 'cust_123',
        'name': 'Ramesh Kumar',
        'uniqueNumber': '42',
        'liters': 2.0,
        'price': 60.0,
      });
    });

    test('Initial payment state is clean / unpaid', () {
      expect(s().hasPayment, isFalse);
      expect(s().paymentReceived, 0.0);
      expect(s().balanceDue, 3600.0);
      expect(s().isFullyPaid, isFalse);
      expect(s().isPartiallyPaid, isFalse);
    });

    test('Save full payment updates state correctly', () async {
      final success = await controller.savePayment(
        receivedAmount: 3600.0,
        note: 'UPI Payment',
        receivedDate: DateTime(2026, 11, 5),
      );

      expect(success, isTrue);
      expect(s().hasPayment, isTrue);
      expect(s().paymentReceived, 3600.0);
      expect(s().balanceDue, 0.0);
      expect(s().isFullyPaid, isTrue);
      expect(s().isPartiallyPaid, isFalse);
      expect(s().paymentNote, 'UPI Payment');
    });

    test('Save partial payment calculates balance correctly', () async {
      final success = await controller.savePayment(
        receivedAmount: 2000.0,
        note: 'Cash advance',
        receivedDate: DateTime(2026, 11, 2),
      );

      expect(success, isTrue);
      expect(s().hasPayment, isTrue);
      expect(s().paymentReceived, 2000.0);
      expect(s().balanceDue, 1600.0);
      expect(s().isFullyPaid, isFalse);
      expect(s().isPartiallyPaid, isTrue);
    });

    test('Delete payment resets payment state', () async {
      await controller.savePayment(
        receivedAmount: 3600.0,
        note: 'Cash',
      );
      expect(s().hasPayment, isTrue);

      final deleted = await controller.deletePayment();
      expect(deleted, isTrue);
      expect(s().hasPayment, isFalse);
      expect(s().paymentReceived, 0.0);
      expect(s().balanceDue, 3600.0);
    });

    test('Payment persists and reloads across controller instances', () async {
      await controller.savePayment(
        receivedAmount: 1500.0,
        note: 'GPay Ref #987654',
      );

      // A fresh screen for the same customer (opens on the same, current month)
      final (newController, fresh) = await open({'id': 'cust_123'});
      await newController.loadPayment();

      expect(fresh().hasPayment, isTrue);
      expect(fresh().paymentReceived, 1500.0);
      expect(fresh().paymentNote, 'GPay Ref #987654');
    });
  });
}

