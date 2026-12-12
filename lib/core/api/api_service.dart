import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:developer' as developer;
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier, kDebugMode;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dairy/core/utils/json.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

class ApiService {
  /// Bumped after every successful change on the server (customer, entry, payment, settings, message),
  /// so every panel showing that data reloads by itself. [lastChangedPath] says what changed.
  static final dataChanged = ValueNotifier<int>(0);
  static String lastChangedPath = '';

  /// Writes that change nothing the panels show.
  static final _readOnlyWrites = RegExp(r'^/(auth/|api/plan-quote|api/create-order|api/create-topup-order)');

  ApiService({String? baseUrl, http.Client? client})
    : _client = client ?? http.Client(),
      baseUrl = _normalizeBaseUrl(
        baseUrl ??
            const String.fromEnvironment(
              'API_BASE_URL',
              defaultValue: 'https://iaj4y-3000.aiccloud.online',
            ),
      );

  final String baseUrl;
  String? _token;
  final http.Client _client;

  static String _normalizeBaseUrl(String value) {
    final normalized = value
        .trim()
        .replaceAll('`', '')
        .replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ArgumentError.value(
        value,
        'baseUrl',
        'Expected an HTTP or HTTPS URL',
      );
    }
    return normalized;
  }

  static const _tokenKey = 'dairy_jwt';
  static const _expiryKey = 'dairy_jwt_expiry';
  static const _lastEmailKey = 'dairy_last_account_email';
  static const _pendingSetupKey = 'dairy_pending_setup';

  /// The sign-up step open when the app was closed, so reopening continues it: {'step': 'google'
  /// (new Google email: setupToken, firstName, lastName), 'profile' or 'defaults'}. Null when none.
  Map<String, dynamic>? pendingSetup;

  Future<void> savePendingSetup(Map<String, dynamic>? step) async {
    pendingSetup = step;
    final p = await SharedPreferences.getInstance();
    if (step == null) {
      await p.remove(_pendingSetupKey);
    } else {
      await p.setString(_pendingSetupKey, jsonEncode(step));
    }
  }
  static const Duration sessionLifetime = Duration(days: 30);

  DateTime? _expiry;

  /// Callback fired when the session expires (either client-side or on 401).
  void Function({String? reason})? onSessionExpired;

  DateTime? get tokenExpiry => _expiry;
  String? get currentToken => _token;

  /// Extracts the expiration date from a JWT token's `exp` claim.
  static DateTime? extractJwtExpiry(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final normalized = base64Url.normalize(parts[1]);
      final payloadJson = utf8.decode(base64Url.decode(normalized));
      final payload = jsonDecode(payloadJson);
      if (payload is Map && payload['exp'] is num) {
        final expSeconds = (payload['exp'] as num).toInt();
        return DateTime.fromMillisecondsSinceEpoch(expSeconds * 1000);
      }
    } catch (_) {}
    return null;
  }

  /// The signed-in account (the token's `sub`), or null when signed out.
  String? get accountId => _token == null ? null : extractJwtSubject(_token!);

  static String? extractJwtSubject(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return payload is Map && payload['sub'] is String ? payload['sub'] as String : null;
    } catch (_) {
      return null;
    }
  }

  /// Whether the current stored JWT token is expired.
  bool get isTokenExpired {
    if (_token == null) return true;
    if (_expiry != null && DateTime.now().isAfter(_expiry!)) {
      return true;
    }
    final jwtExp = extractJwtExpiry(_token!);
    if (jwtExp != null && DateTime.now().isAfter(jwtExp)) {
      return true;
    }
    return false;
  }

  Future<void> loadSession() async {
    final preferences = await SharedPreferences.getInstance();
    try {
      final raw = preferences.getString(_pendingSetupKey);
      pendingSetup = raw == null ? null : Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      pendingSetup = null;
    }
    final token = preferences.getString(_tokenKey);
    final expiry = preferences.getInt(_expiryKey);
    if (token != null && token.trim().isNotEmpty) {
      final jwtExp = extractJwtExpiry(token);
      final storedExpiry =
          expiry != null ? DateTime.fromMillisecondsSinceEpoch(expiry) : null;
      final effectiveExpiry = jwtExp ?? storedExpiry ?? DateTime.now().add(sessionLifetime);

      if (DateTime.now().isBefore(effectiveExpiry)) {
        _token = token;
        _expiry = effectiveExpiry;
        return;
      }
    }

    _token = null;
    _expiry = null;
    await preferences.remove(_tokenKey);
    await preferences.remove(_expiryKey);
  }

  bool get hasSession => _token != null && !isTokenExpired;
  String? get token => _token;

  Future<Map<String, dynamic>> login(String email, String password) async {
    return _authenticate(
      '/auth/login',
      {'email': email, 'password': password},
      loaderMessage: 'Logging in...',
    );
  }

  /// Signs in with a Google ID token. A new email gets needsSetup + setupToken and no session yet.
  Future<Map<String, dynamic>> googleLogin(String idToken) {
    // The Google button shows its own spinner.
    return _authenticate('/auth/google', {'idToken': idToken}, showLoader: false);
  }

  /// Creates the Google account from its setup page, then signs in.
  Future<Map<String, dynamic>> completeGoogleSignup({
    required String setupToken,
    required String firstName,
    required String lastName,
    required String dairyName,
    required String phoneNumber,
  }) {
    return _authenticate(
      '/auth/google/complete',
      {
        'setupToken': setupToken,
        'firstName': firstName,
        'lastName': lastName,
        'dairyName': dairyName,
        'phoneNumber': phoneNumber,
      },
      loaderMessage: 'Creating dairy account...',
    );
  }

  Future<Map<String, dynamic>> signup(
    String firstName,
    String lastName,
    String email,
    String password,
    String dairyName, {
    String? phoneNumber,
  }) async {
    final payload = <String, dynamic>{
      'firstName': firstName,
      'lastName': lastName,
      'email': email,
      'password': password,
      'dairyName': dairyName,
    };
    if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
      payload['phoneNumber'] = phoneNumber.trim();
    }
    return _authenticate(
      '/auth/signup',
      payload,
      loaderMessage: 'Creating dairy account...',
    );
  }

  Future<Map<String, dynamic>> verifyEmail(String email, String code) async {
    return _authenticate(
      '/auth/verify-email',
      {'email': email, 'code': code},
      loaderMessage: 'Verifying code...',
    );
  }

  Future<Map<String, dynamic>> resendVerification(String email) {
    return _postAuth(
      '/auth/resend-verification',
      {'email': email},
      loaderMessage: 'Sending verification code...',
    );
  }

  Future<Map<String, dynamic>> requestPasswordReset(String email) {
    return _postAuth(
      '/auth/forgot-password',
      {'email': email},
      loaderMessage: 'Sending reset code...',
    );
  }

  Future<void> resetPassword(
    String email,
    String code,
    String newPassword,
  ) async {
    await _postAuth(
      '/auth/reset-password',
      {
        'email': email,
        'code': code,
        'newPassword': newPassword,
      },
      loaderMessage: 'Resetting password...',
    );
  }

  Future<String?> getLastAccountEmail() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_lastEmailKey);
  }

  Future<void> saveLastAccountEmail(String email) async {
    final clean = email.trim();
    if (clean.isNotEmpty) {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_lastEmailKey, clean);
    }
  }

  Future<Map<String, dynamic>> _postAuth(
    String path,
    Map<String, dynamic> body, {
    String? loaderMessage,
  }) async {
    final response = await _send(
      'POST',
      path,
      body: body,
      includeAuth: false,
      showLoader: true,
      loaderMessage: loaderMessage,
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<List<Map<String, dynamic>>> getCustomers() async {
    final response = await _send('GET', '/customers');
    final data = await decodeJson(response.body);
    final list = data is List
        ? data
        : data is Map
        ? (data['customers'] as List? ?? [])
        : <dynamic>[];
    final result = list
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
    result.sort((a, b) {
      final aNum = int.tryParse(
              '${a['uniqueNumber'] ?? a['customerNumber'] ?? ''}') ??
          999999;
      final bNum = int.tryParse(
              '${b['uniqueNumber'] ?? b['customerNumber'] ?? ''}') ??
          999999;
      return aNum.compareTo(bNum);
    });
    return result;
  }

  Future<Map<String, dynamic>> deleteCustomer(String customerId) async {
    final response = await _send(
      'DELETE',
      '/customers/$customerId',
      showLoader: true,
      loaderMessage: 'Deleting customer...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> getBootstrapData({String? date}) async {
    final query = date != null && date.trim().isNotEmpty ? '?date=$date' : '';
    final response = await _send('GET', '/customers/bootstrap$query');
    return Map<String, dynamic>.from(await decodeJson(response.body) as Map);
  }

  Future<List<Map<String, dynamic>>> getMonthlyBillsSummary({
    required int year,
    required int month,
  }) async {
    final response = await _send(
      'GET',
      '/customers/monthly-bills?year=$year&month=$month',
    );
    final data = await decodeJson(response.body);
    final list = data is List ? data : <dynamic>[];
    return list
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Map<String, dynamic>> getSettings() async {
    final response = await _send('GET', '/settings');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  final _planQuotes = <String, Map<String, dynamic>>{};

  /// Last server price for this exact selection, so the plans screen shows it at once.
  Map<String, dynamic>? cachedPlanQuote(Map<String, dynamic> selection) =>
      _planQuotes[jsonEncode(selection)];

  /// Prices depend on the current plan (upgrade credit), so drop them once it changes.
  void clearPlanQuotes() => _planQuotes.clear();

  /// Server price for a plan selection (tier, periodMonths, weekly, customers...).
  Future<Map<String, dynamic>> planQuote(Map<String, dynamic> selection) async {
    final response = await _send('POST', '/api/plan-quote', body: selection);
    final quote = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    _planQuotes[jsonEncode(selection)] = quote;
    return quote;
  }

  /// Razorpay order for the selection: order_id, amount (paise), currency, key_id.
  Future<Map<String, dynamic>> createPlanOrder(
      Map<String, dynamic> selection) async {
    final response = await _send('POST', '/api/create-order',
        body: selection, showLoader: true, loaderMessage: 'Starting payment...');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// This account's purchases (plans and extra messages), newest first; `hasMore` for paging.
  Future<Map<String, dynamic>> getPaymentHistory({int page = 1}) async {
    final response = await _send('GET', '/api/payments/history?page=$page');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// Test server only: clears the plan and restarts the free trial.
  Future<Map<String, dynamic>> resetPlanForTesting() async {
    final response = await _send('POST', '/api/dev/reset-plan', showLoader: true, loaderMessage: 'Resetting plan...');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// Razorpay order for [messages] extra WhatsApp messages (₹0.25 each; they carry over).
  Future<Map<String, dynamic>> createTopupOrder(int messages) async {
    final response = await _send('POST', '/api/create-topup-order',
        body: {'messages': messages}, showLoader: true, loaderMessage: 'Starting payment...');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// Checks the Razorpay signature on the server and turns the plan on.
  Future<Map<String, dynamic>> verifyPlanPayment({
    required String paymentId,
    required String orderId,
    required String signature,
  }) async {
    final response = await _send(
      'POST',
      '/api/verify-payment',
      body: {
        'razorpay_payment_id': paymentId,
        'razorpay_order_id': orderId,
        'razorpay_signature': signature,
      },
      showLoader: true,
      loaderMessage: 'Confirming payment...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> getProfile() async {
    final response = await _send('GET', '/auth/profile');
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await _send(
      'PATCH',
      '/auth/password',
      body: {'currentPassword': currentPassword, 'newPassword': newPassword},
      showLoader: true,
      loaderMessage: 'Updating password...',
    );
  }

  /// Soft delete: the server keeps everything, and signing in again restores the account.
  Future<void> deleteAccount() async {
    await _send('DELETE', '/auth/account', showLoader: true, loaderMessage: 'Deleting account...');
  }

  Future<Map<String, dynamic>> updateSettings({
    required double defaultLiters,
    required double defaultPrice,
  }) async {
    final response = await _send(
      'PATCH',
      '/settings',
      body: {'defaultLiters': defaultLiters, 'defaultPrice': defaultPrice},
      showLoader: true,
      loaderMessage: 'Saving settings...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> setOtherItemsEnabled(bool enabled) async {
    final response = await _send(
      'PATCH',
      '/settings',
      body: {'otherItemsEnabled': enabled},
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  /// Records a non-milk item (ghee, paneer...) billed with the customer's month.
  Future<Map<String, dynamic>> addOtherItem(
    String customerId, {
    required DateTime date,
    required String name,
    required double amount,
  }) async {
    final response = await _send(
      'POST',
      '/customers/$customerId/other-items',
      body: {
        'entryDate': date.toIso8601String().substring(0, 10),
        'name': name,
        'amount': amount,
      },
    );
    notifyEntryChanged();
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> deleteOtherItem(String customerId, String itemId) async {
    await _send(
      'DELETE',
      '/customers/$customerId/other-items/$itemId',
      showLoader: true,
      loaderMessage: 'Deleting item...',
    );
    notifyEntryChanged();
  }

  Future<Map<String, dynamic>> createCustomer(
    Map<String, dynamic> customer,
  ) async {
    final response = await _send(
      'POST',
      '/customers',
      body: customer,
      showLoader: true,
      loaderMessage: 'Adding customer...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> bulkCreateCustomers(
    List<Map<String, dynamic>> customers,
  ) async {
    final response = await _send(
      'POST',
      '/customers/bulk',
      body: {'customers': customers},
      showLoader: true,
      loaderMessage: 'Adding customers in bulk...',
      timeout: const Duration(seconds: 90),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> scanCustomerCards(
    List<String> base64Images, {
    String? apiKey,
  }) async {
    final Map<String, dynamic> body = {'images': base64Images};
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      body['apiKey'] = apiKey.trim();
    }
    final response = await _send(
      'POST',
      '/customers/scan-cards',
      body: body,
      showLoader: true,
      loaderMessage: 'Analyzing card images...',
      timeout: const Duration(seconds: 120),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> updateCustomer(
    String customerId,
    Map<String, dynamic> customer,
  ) async {
    final response = await _send(
      'PATCH',
      '/customers/$customerId',
      body: customer,
      showLoader: true,
      loaderMessage: 'Updating customer...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> addMilkEntry(
    String customerId, {
    required DateTime date,
    required double liters,
    required double price,
    String? mode,
  }) async {
    if (customerId.trim().isEmpty) {
      throw const ApiException(0, 'Cannot save entry: customer ID is missing.');
    }
    final body = <String, dynamic>{
      'entryDate': date.toIso8601String().substring(0, 10),
      'liters': liters,
      'price': price,
    };
    if (mode != null && mode.isNotEmpty) {
      body['mode'] = mode;
    }
    final response = await _send(
      'POST',
      '/customers/$customerId/entries',
      body: body,
      showLoader: true,
      loaderMessage: 'Saving milk entry...',
    );
    notifyEntryChanged();
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<List<Map<String, dynamic>>> getMilkEntries(
    String customerId, {
    String? month,
  }) async {
    final query = (month != null && month.isNotEmpty) ? '?month=$month' : '';
    final response = await _send('GET', '/customers/$customerId/entries$query');
    final data = jsonDecode(response.body);
    final list = data is List
        ? data
        : data is Map
        ? (data['entries'] as List? ?? [])
        : <dynamic>[];
    return list
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  static double _asDouble(dynamic value, [double fallback = 0.0]) {
    if (value is num) return value.toDouble();
    if (value == null) return fallback;
    return double.tryParse(value.toString().replaceAll(',', '.')) ?? fallback;
  }

  Future<Map<String, dynamic>> getMilkEntriesForMonth(
    String customerId, {
    required int year,
    required int month,
  }) async {
    final response = await _send(
      'GET',
      '/customers/$customerId/entries?year=$year&month=$month',
    );
    final data = jsonDecode(response.body);
    if (data is Map) {
      final map = Map<String, dynamic>.from(data);
      _cacheMonth(customerId, year, month, entries: map);
      return map;
    }
    if (data is List) {
      final entries = data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final totalLiters = entries.fold<double>(
        0.0,
        (sum, e) => sum + _asDouble(e['liters']),
      );
      final totalAmount = entries.fold<double>(
        0.0,
        (sum, e) => sum + _asDouble(e['total']),
      );
      final daysInMonth = DateTime(year, month + 1, 0).day;
      return {
        'year': year,
        'month': month,
        'daysInMonth': daysInMonth,
        'entriesCount': entries.length,
        'totalLiters': totalLiters,
        'totalAmount': totalAmount,
        'entries': entries,
      };
    }
    return {};
  }

  Future<Map<String, dynamic>> deleteMilkEntry(
    String customerId,
    String entryId,
  ) async {
    final response = await _send(
      'DELETE',
      '/customers/$customerId/entries/$entryId',
      showLoader: true,
      loaderMessage: 'Deleting milk entry...',
    );
    final body = response.body.trim();
    notifyEntryChanged();
    if (body.isEmpty) return {'success': true};
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return {'success': true};
  }

  Future<Map<String, dynamic>> sendWhatsAppBill(
    Map<String, dynamic> payload,
  ) async {
    final response = await _send(
      'POST',
      '/whatsapp/send-bill',
      body: payload,
      showLoader: true,
      loaderMessage: 'Sending WhatsApp bill...',
      timeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> sendWhatsAppText({
    required String to,
    required String message,
  }) async {
    final response = await _send(
      'POST',
      '/whatsapp/send-text',
      body: {'to': to, 'message': message},
      showLoader: true,
      loaderMessage: 'Sending message...',
      timeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> sendDailyWhatsAppEntry({
    required String customerId,
    required String date,
    String? message,
    String? language,
  }) async {
    final body = <String, dynamic>{
      'customerId': customerId,
      'date': date,
      // Picks the localized daily template (milk_daily_bill_*) on the server.
      'language': ?language,
    };
    if (message != null && message.trim().isNotEmpty) {
      body['message'] = message.trim();
    }
    final response = await _send(
      'POST',
      '/whatsapp/send-daily-entry',
      body: body,
      showLoader: true,
      loaderMessage: 'Sending daily entry...',
      timeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> sendBulkDailyWhatsAppEntries({
    required List<String> customerIds,
    required String date,
    String? language,
  }) async {
    final response = await _send(
      'POST',
      '/whatsapp/send-daily-entry-bulk',
      body: {
        'customerIds': customerIds,
        'date': date,
        'language': ?language,
      },
      showLoader: true,
      loaderMessage: 'Sending bulk entries...',
      timeout: const Duration(seconds: 60),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> getBulkJobStatus(
    String jobId, {
    bool showLoader = false,
  }) async {
    final response = await _send(
      'GET',
      '/whatsapp/bulk-job/$jobId',
      showLoader: showLoader,
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<Map<String, dynamic>> getDailySummary({
    String? date,
    bool showLoader = false,
  }) async {
    final query = date != null ? '?date=$date' : '';
    final response = await _send(
      'GET',
      '/whatsapp/daily-summary$query',
      showLoader: showLoader,
      loaderMessage: 'Loading daily summary...',
    );
    final res = Map<String, dynamic>.from(await decodeJson(response.body) as Map);
    final key = date ?? '${res['date'] ?? ''}';
    if (key.isNotEmpty) {
      _dailySummaries[key] = res;
      unawaited(_persistDailySummary(key, res));
    }
    return res;
  }

  // Messages list per day, so the Messages tab opens instantly (also right after a restart).
  final _dailySummaries = <String, Map<String, dynamic>>{};
  static const _dailySummaryKey = 'daily_summary_cache';

  Future<void> _persistDailySummary(String date, Map<String, dynamic> data) async {
    try {
      // Only the last day loaded is kept on disk: that is the one the tab opens on.
      await (await SharedPreferences.getInstance())
          .setString(_dailySummaryKey, jsonEncode({'date': date, 'data': data}));
    } catch (_) {}
  }

  /// Last daily summary seen for [date] (memory, else disk), or null.
  Future<Map<String, dynamic>?> cachedDailySummary(String date) async {
    final mem = _dailySummaries[date];
    if (mem != null) return mem;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_dailySummaryKey);
      if (raw == null) return null;
      final saved = await decodeJson(raw) as Map;
      if (saved['date'] != date) return null;
      return _dailySummaries[date] = Map<String, dynamic>.from(saved['data'] as Map);
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> updateDailyMessageStatus({
    required String customerId,
    required String date,
    required String status,
    String? messageContent,
    String? errorMessage,
  }) async {
    final body = <String, dynamic>{
      'customerId': customerId,
      'date': date,
      'status': status,
    };
    if (messageContent != null) body['messageContent'] = messageContent;
    if (errorMessage != null) body['errorMessage'] = errorMessage;

    final response = await _send(
      'POST',
      '/whatsapp/daily-message-status',
      body: body,
      showLoader: false,
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<List<Map<String, dynamic>>> getCustomerMessageHistory(
    String customerId,
  ) async {
    final response = await _send(
      'GET',
      '/whatsapp/customers/$customerId/history',
      showLoader: false,
    );
    final data = jsonDecode(response.body);
    final list = data is List ? data : <dynamic>[];
    return list
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<Map<String, dynamic>> updateProfile({
    String? firstName,
    String? lastName,
    String? phoneNumber,
    String? dairyName,
  }) async {
    final body = <String, dynamic>{};
    if (firstName != null) body['firstName'] = firstName;
    if (lastName != null) body['lastName'] = lastName;
    if (phoneNumber != null) body['phoneNumber'] = phoneNumber;
    if (dairyName != null) body['dairyName'] = dairyName;

    final response = await _send(
      'PATCH',
      '/auth/profile',
      body: body,
      showLoader: true,
      loaderMessage: 'Saving profile...',
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> logout() async {
    _token = null;
    _expiry = null;
    // Pending refetches would fire without a token and raise a false "session expired".
    for (final t in _refetchTimers.values) {
      t.cancel();
    }
    _refetchTimers.clear();
    _monthCache.clear();
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_tokenKey);
    await preferences.remove(_expiryKey);
    // Nothing of this account may show for the next one signing in on this phone.
    await _forgetAccountData();
  }

  /// Clears what belongs to the signed-in account (QR, cached message lists), in memory and on disk.
  Future<void> _forgetAccountData() async {
    _paymentQr = null;
    _paymentQrLoaded = false;
    _dailySummaries.clear();
    pendingSetup = null; // another account's unfinished sign-up must never resume
    final p = await SharedPreferences.getInstance();
    await p.remove(_pendingSetupKey);
    await p.remove(_paymentQrKey);
    await p.remove(_legacyPaymentQrKey);
    await p.remove(_dailySummaryKey);
    for (final key in p.getKeys().where((k) => k.startsWith('payment_')).toList()) {
      await p.remove(key);
    }
    _countPending();
  }

  // ---- Payment QR: saved on the server per account; memory + disk copy of the signed-in account's.
  static const _paymentQrKey = 'payment_qr_cache';
  static const _legacyPaymentQrKey = 'payment_qr_b64'; // old phone-only copy, not tied to an account
  Uint8List? _paymentQr;
  bool _paymentQrLoaded = false;

  /// This account's payment QR, or null. Asks the server once per sign-in; offline, the saved copy.
  Future<Uint8List?> getPaymentQr() async {
    if (_paymentQrLoaded) return _paymentQr;
    try {
      final response = await _send('GET', '/settings/payment-qr');
      final image = (jsonDecode(response.body) as Map)['image'] as String?;
      _rememberPaymentQr(image);
      return _paymentQr;
    } on ApiException catch (e) {
      if (e.statusCode == 401) rethrow;
    } catch (_) {}
    final saved = (await SharedPreferences.getInstance()).getString(_paymentQrKey);
    return saved == null ? null : base64Decode(saved);
  }

  /// Saves (bytes) or removes (null) this account's payment QR on the server.
  Future<void> setPaymentQr(Uint8List? bytes) async {
    final response = await _send('PUT', '/settings/payment-qr',
        body: {'image': bytes == null ? null : base64Encode(bytes)},
        showLoader: true,
        loaderMessage: 'Saving payment QR...');
    _rememberPaymentQr((jsonDecode(response.body) as Map)['image'] as String?);
  }

  void _rememberPaymentQr(String? image) {
    _paymentQr = image == null ? null : base64Decode(image);
    _paymentQrLoaded = true;
    unawaited(SharedPreferences.getInstance().then((p) async {
      if (image == null) {
        await p.remove(_paymentQrKey);
      } else {
        await p.setString(_paymentQrKey, image);
      }
      await p.remove(_legacyPaymentQrKey);
    }));
  }


  Future<Map<String, dynamic>> _authenticate(
    String path,
    Map<String, dynamic> body, {
    String? loaderMessage,
    bool showLoader = true,
  }) async {
    final response = await _send(
      'POST',
      path,
      body: body,
      includeAuth: false,
      showLoader: showLoader,
      loaderMessage: loaderMessage,
    );
    final data = Map<String, dynamic>.from(jsonDecode(response.body) as Map);
    final token = data['token'] ?? data['accessToken'];
    if (token is String) {
      // A fresh sign-in may be a different account: drop the previous one's QR and message list.
      await _forgetAccountData();
      _token = token;
      _countPending(); // the new account sees only its own queued entries
      final jwtExp = extractJwtExpiry(token);
      DateTime expiryDate;
      if (jwtExp != null) {
        expiryDate = jwtExp;
      } else if (data['expiresIn'] is num) {
        expiryDate = DateTime.now().add(
          Duration(seconds: (data['expiresIn'] as num).toInt()),
        );
      } else {
        expiryDate = DateTime.now().add(sessionLifetime);
      }
      _expiry = expiryDate;

      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_tokenKey, token);
      await preferences.setInt(_expiryKey, expiryDate.millisecondsSinceEpoch);
      unawaited(flushOutbox()); // entries saved before a logout or expiry
      if (body['email'] is String) {
        await preferences.setString(_lastEmailKey, (body['email'] as String).trim());
      }
    }
    return data;
  }

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool includeAuth = true,
    bool showLoader = false,
    String? loaderMessage,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    if (includeAuth) {
      if (_token == null || isTokenExpired) {
        developer.log(
          'Token missing or expired before $method $path. Triggering session expiry.',
          name: 'ApiService',
        );
        onSessionExpired?.call(reason: 'Session expired. Please log in again.');
        throw const ApiException(401, 'Session expired. Please log in again.');
      }
    }

    final headers = <String, String>{'Content-Type': 'application/json'};
    if (includeAuth && _token != null) {
      final token = _token!;
      headers['Authorization'] = 'Bearer $token';
    }
    final uri = Uri.parse('$baseUrl$path');
    // Body logging re-encodes whole payloads (incl. base64 images); debug builds only.
    if (kDebugMode) {
      developer.log(
        '$method $path${body == null ? '' : ' body=${jsonEncode(body)}'}',
        name: 'ApiService',
      );
    }
    if (showLoader) {
      DairyMilkLoadingService.show(message: loaderMessage);
    }
    late final http.Response response;
    try {
      response = switch (method) {
        'GET' =>
          await _client
              .get(uri, headers: headers)
              .timeout(timeout),
        'POST' =>
          await _client
              // No body still sends an empty JSON object: the server's JSON parser rejects "null".
              .post(uri, headers: headers, body: jsonEncode(body ?? const <String, dynamic>{}))
              .timeout(timeout),
        'PATCH' =>
          await _client
              .patch(uri, headers: headers, body: jsonEncode(body ?? const <String, dynamic>{}))
              .timeout(timeout),
        'PUT' =>
          await _client
              .put(uri, headers: headers, body: jsonEncode(body ?? const <String, dynamic>{}))
              .timeout(timeout),
        'DELETE' =>
          await _client
              .delete(uri, headers: headers)
              .timeout(timeout),
        _ => throw UnsupportedError('Unsupported HTTP method: $method'),
      };
    } on SocketException catch (error, stackTrace) {
      developer.log(
        '$method $path socket error: $error',
        name: 'ApiService',
        error: error,
        stackTrace: stackTrace,
      );
      throw const ApiException(
        0,
        'Could not connect to the server. Check the API URL and backend.',
      );
    } on TimeoutException catch (error, stackTrace) {
      developer.log(
        '  timed out: $error',
        name: 'ApiService',
        error: error,
        stackTrace: stackTrace,
      );
      throw const ApiException(
        0,
        'The server took too long to respond. Check the backend and try again.',
      );
    } on http.ClientException catch (error, stackTrace) {
      developer.log(
        '$method $path client error: $error',
        name: 'ApiService',
        error: error,
        stackTrace: stackTrace,
      );
      throw const ApiException(0, 'Network request failed. Try again.');
    } finally {
      if (showLoader) {
        DairyMilkLoadingService.hide();
      }
    }
    if (kDebugMode) {
      developer.log(
        '$method $path -> ${response.statusCode} ${response.body}',
        name: 'ApiService',
      );
    }
    if (includeAuth && response.statusCode == 401) {
      developer.log(
        'Received 401 Unauthorized for $method $path. Triggering session expiry.',
        name: 'ApiService',
      );
      onSessionExpired?.call(
        reason: _message(response.statusCode, response.body),
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        response.statusCode,
        _message(response.statusCode, response.body),
      );
    }
    if (method != 'GET' && !_readOnlyWrites.hasMatch(path)) {
      lastChangedPath = path;
      dataChanged.value++;
    }
    if (method != 'GET') {
      final changed = RegExp(r'^/customers/([^/?]+)').firstMatch(path)?.group(1);
      if (changed != null && changed != 'bulk' && changed != 'scan-cards') {
        _invalidateCustomerMonths(changed);
      }
    }
    return response;
  }

  // ─── Milk entry outbox: kept on the phone first, then sent in order until the server accepts ───

  static const _outboxKey = 'dairy_entry_outbox';
  List<Map<String, dynamic>>? _outbox;
  Future<void>? _flushing;
  Timer? _outboxRetry;

  /// Entries saved on this phone that the server has not accepted yet.
  final ValueNotifier<int> pendingEntries = ValueNotifier(0);

  /// Counts entries the server has accepted. A read that started before the count changed
  /// may miss the entry, so callers fetch again instead of showing it.
  int entriesDelivered = 0;

  /// The day's entry as the server saved it (customerId, entryDate, liters, price, total),
  /// sent synchronously right after it leaves the outbox, so screens never count it twice.
  Stream<Map<String, dynamic>> get deliveredEntries => _delivered.stream;
  final _delivered = StreamController<Map<String, dynamic>>.broadcast(sync: true);

  /// Set when the server refuses a queued entry for good, so the UI can tell the user.
  final ValueNotifier<String?> rejectedEntry = ValueNotifier(null);

  /// Entries queued by another account on this phone stay queued (and hidden) until that account
  /// signs in again: they must never be sent with, or shown to, someone else's login.
  /// Entries saved before accounts were recorded belong to whoever is signed in.
  bool _isMine(Map<String, dynamic> e) => e['account'] == null || e['account'] == accountId;

  void _countPending() => pendingEntries.value = (_outbox ?? const []).where(_isMine).length;

  Future<List<Map<String, dynamic>>> _loadOutbox() async {
    if (_outbox == null) {
      final raw = (await SharedPreferences.getInstance()).getString(_outboxKey);
      _outbox ??= raw == null
          ? []
          : (jsonDecode(raw) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    _countPending();
    return _outbox!;
  }

  /// Reads the saved queue from the phone, so [queuedEntries] is right from startup.
  Future<void> loadOutbox() => _loadOutbox();

  Future<void> _saveOutbox() async {
    _countPending();
    final ok = await (await SharedPreferences.getInstance()).setString(_outboxKey, jsonEncode(_outbox));
    if (!ok) throw const ApiException(0, 'Could not save the entry on this phone.');
  }

  /// Random v4 UUID; the server applies each request ID once, so retries never double milk.
  static String _newRequestId() {
    final random = Random.secure();
    final b = List<int>.generate(16, (_) => random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  /// Queued entries the server has not accepted yet, oldest first, optionally for one
  /// customer and/or date ('YYYY-MM-DD'). Screens lay these over server data so a save
  /// shows at once and a slow server reply can't hide it.
  List<Map<String, dynamic>> queuedEntries({String? customerId, String? date}) => [
        for (final e in _outbox ?? const <Map<String, dynamic>>[])
          if (_isMine(e) &&
              (customerId == null || e['customerId'] == customerId) &&
              (date == null || e['entryDate'] == date))
            e,
      ];

  /// The day's entry after applying [queued] on top of [existing], with the server's math:
  /// 'replace' (or no entry yet) sets liters, otherwise liters add up; the new price wins;
  /// total = round(liters * price, 2), or 0 when either is 0.
  static Map<String, dynamic> mergeEntry(Map? existing, Map queued) {
    double r2(num v) => (v * 100 + (v >= 0 ? 1e-7 : -1e-7)).round() / 100;
    final liters = r2(_asDouble(queued['liters']));
    final price = r2(_asDouble(queued['price']));
    final total = existing == null || queued['mode'] == 'replace'
        ? liters
        : r2(_asDouble(existing['liters']) + liters);
    return {
      ...?existing?.cast<String, dynamic>(),
      'entryDate': queued['entryDate'],
      'liters': total,
      'price': price,
      'total': total > 0 && price > 0 ? r2(total * price) : 0.0,
    };
  }

  /// Saves a milk entry on the phone and returns at once; [flushOutbox] delivers it.
  /// Throws only if the phone itself could not store it.
  Future<void> queueMilkEntry(
    String customerId, {
    required DateTime date,
    required double liters,
    required double price,
    String? mode,
  }) async {
    if (customerId.trim().isEmpty) {
      throw const ApiException(0, 'Cannot save entry: customer ID is missing.');
    }
    final outbox = await _loadOutbox();
    outbox.add({
      'customerId': customerId,
      if (accountId != null) 'account': accountId,
      'requestId': _newRequestId(),
      'entryDate': date.toIso8601String().substring(0, 10),
      'liters': liters,
      'price': price,
      if (mode != null && mode.isNotEmpty) 'mode': mode,
    });
    try {
      await _saveOutbox();
    } catch (_) {
      outbox.removeLast();
      _countPending();
      rethrow;
    }
    unawaited(flushOutbox());
  }

  /// Sends queued entries oldest first. Network, auth and server errors keep the entry
  /// and retry later; an entry leaves the queue only once the server has answered it.
  Future<void> flushOutbox() => _flushing ??= () async {
    _outboxRetry?.cancel();
    try {
      final outbox = await _loadOutbox();
      while (hasSession) {
        final index = outbox.indexWhere(_isMine);
        if (index < 0) break;
        final item = outbox[index];
        Map<String, dynamic>? saved; // the day's entry as the server stored it
        var accepted = false;
        try {
          final response = await _send(
            'POST',
            '/customers/${item['customerId']}/entries',
            body: Map<String, dynamic>.from(item)
              ..remove('customerId')
              ..remove('account'),
          );
          accepted = true;
          final body = jsonDecode(response.body);
          if (body is Map && body['liters'] is num) {
            saved = {
              'customerId': item['customerId'],
              'entryDate': item['entryDate'],
              'liters': body['liters'],
              'price': body['price'],
              'total': body['total'],
            };
          }
        } on FormatException {
          // Accepted but unreadable reply: screens pick it up on their next server read.
        } on ApiException catch (e) {
          final s = e.statusCode;
          if (s == 0 || s == 401 || s == 408 || s == 429 || s >= 500) rethrow;
          // shortcut: a 4xx (customer deleted, bad data) can never succeed, so it is dropped
          // and shown once; upgrade to a review list if users hit this.
          rejectedEntry.value = '${item['entryDate']}: ${e.message}';
        }
        outbox.removeAt(index);
        if (accepted) entriesDelivered++;
        if (saved != null) _delivered.add(saved);
        await _saveOutbox();
        notifyEntryChanged();
      }
    } catch (e) {
      developer.log('Entry outbox will retry: $e', name: 'ApiService');
      _outboxRetry = Timer(const Duration(seconds: 15), flushOutbox);
    } finally {
      _flushing = null;
    }
  }();

  // ─── Month cache: every customer's bill + entries, prefetched for instant screens ─────

  /// '$customerId|$year|$month' -> {'month': entries payload, 'summary': bill summary}
  final Map<String, Map<String, dynamic>> _monthCache = {};
  final Map<String, Timer> _refetchTimers = {};
  Future<void>? _prefetching;

  static String _monthKey(String cid, int year, int month) => '$cid|$year|$month';

  /// Cached bill/entries for a customer month, or null if not fetched yet.
  Map<String, dynamic>? cachedMonth(String customerId, int year, int month) =>
      _monthCache[_monthKey(customerId, year, month)];

  void _cacheMonth(String cid, int year, int month, {Map<String, dynamic>? entries, Map<String, dynamic>? summary}) {
    final slot = _monthCache.putIfAbsent(_monthKey(cid, year, month), () => {});
    if (entries != null) slot['month'] = entries;
    if (summary != null) slot['summary'] = summary;
  }

  /// One request fetches every customer's bill and entries for the month (default: current month).
  Future<void> prefetchMonthBundle({int? year, int? month}) {
    if (!hasSession) return Future.value();
    return _prefetching ??= () async {
      final now = DateTime.now();
      final y = year ?? now.year, m = month ?? now.month;
      try {
        final response = await _send('GET', '/customers/monthly-bills?year=$y&month=$m&entries=1');
        final data = jsonDecode(response.body);
        for (final item in (data is List ? data : const []).whereType<Map>()) {
          final cid = '${item['customerId'] ?? ''}'.trim();
          final entries = item['monthEntries'];
          if (cid.isEmpty || entries is! Map) continue;
          final summary = Map<String, dynamic>.from(item)..remove('monthEntries');
          _cacheMonth(cid, y, m, entries: Map<String, dynamic>.from(entries), summary: summary);
        }
      } catch (e) {
        developer.log('Month prefetch failed: $e', name: 'ApiService');
      } finally {
        _prefetching = null;
      }
    }();
  }

  /// Drops a customer's cached months after a change, then refills them in the background
  /// unless the open screen already reloaded them.
  void _invalidateCustomerMonths(String cid) {
    final months = _monthCache.keys.where((k) => k.startsWith('$cid|')).toList();
    if (months.isEmpty) return;
    months.forEach(_monthCache.remove);
    _refetchTimers[cid]?.cancel();
    _refetchTimers[cid] = Timer(const Duration(milliseconds: 1500), () {
      _refetchTimers.remove(cid);
      for (final key in months) {
        if (_monthCache[key]?['month'] != null && _monthCache[key]?['summary'] != null) continue;
        final parts = key.split('|');
        final y = int.parse(parts[1]), m = int.parse(parts[2]);
        Future.wait([
          getMilkEntriesForMonth(cid, year: y, month: m),
          getCustomerBillSummary(customerId: cid, year: y, month: m),
        ]).catchError((_) => <Map<String, dynamic>>[]);
      }
    });
  }

  // ─── Payment Entry Storage (Backend synced with local offline cache) ──────────
  // Key format: payment_{customerId}_{year}_{month}

  static String _paymentKey(String customerId, int year, int month) =>
      'payment_${customerId}_${year}_$month';

  final List<void Function(String customerId, int year, int month)>
      _paymentListeners = [];

  void addPaymentChangeListener(
      void Function(String customerId, int year, int month) listener) {
    if (!_paymentListeners.contains(listener)) {
      _paymentListeners.add(listener);
    }
  }

  void removePaymentChangeListener(
      void Function(String customerId, int year, int month) listener) {
    _paymentListeners.remove(listener);
  }

  void notifyPaymentChanged(String customerId, int year, int month) {
    for (final cb in List.of(_paymentListeners)) {
      try {
        cb(customerId, year, month);
      } catch (_) {}
    }
  }

  final List<void Function()> _entryListeners = [];

  void addEntryChangeListener(void Function() listener) {
    if (!_entryListeners.contains(listener)) {
      _entryListeners.add(listener);
    }
  }

  void removeEntryChangeListener(void Function() listener) {
    _entryListeners.remove(listener);
  }

  void notifyEntryChanged() {
    for (final cb in List.of(_entryListeners)) {
      try {
        cb();
      } catch (_) {}
    }
  }

  /// Fetch single customer's consolidated bill and debt ledger summary.
  Future<Map<String, dynamic>> getCustomerBillSummary({
    required String customerId,
    required int year,
    required int month,
  }) async {
    if (customerId.isEmpty) return <String, dynamic>{};
    if (hasSession) {
      try {
        final response = await _send(
          'GET',
          '/customers/$customerId/bill-summary?year=$year&month=$month',
        );
        if (response.statusCode >= 200 &&
            response.statusCode < 300 &&
            response.body.trim().isNotEmpty) {
          final decoded = jsonDecode(response.body);
          if (decoded != null && decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            _cacheMonth(customerId, year, month, summary: map);
            return map;
          }
        }
      } catch (_) {}
    }

    try {
      final list = await getMonthlyBillsSummary(year: year, month: month);
      for (final m in list) {
        final cid = '${m['customerId'] ?? m['customer']?['id']}'.trim();
        if (cid == customerId) return m;
      }
    } catch (_) {}

    return <String, dynamic>{};
  }

  /// Save a payment entry for a customer for a specific month.
  Future<Map<String, dynamic>> savePaymentEntry({
    required String customerId,
    required int year,
    required int month,
    required double billAmount,
    required double receivedAmount,
    String? note,
    DateTime? receivedDate,
  }) async {
    final cleanCustomerId = customerId.trim();
    final safeBillAmount = double.parse(
        (billAmount.isNaN ? 0.0 : billAmount).toStringAsFixed(2));
    final safeReceivedAmount = double.parse(
        (receivedAmount.isNaN ? 0.0 : receivedAmount).toStringAsFixed(2));
    final dateObj = receivedDate ?? DateTime.now();
    final safeDateIso = dateObj.toUtc().toIso8601String();

    final prefs = await SharedPreferences.getInstance();
    final key = _paymentKey(cleanCustomerId, year, month);
    final paymentData = {
      'customerId': cleanCustomerId,
      'year': year,
      'month': month,
      'billAmount': safeBillAmount,
      'receivedAmount': safeReceivedAmount,
      'note': note ?? '',
      'receivedDate': safeDateIso,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await prefs.setString(key, jsonEncode(paymentData));

    if (hasSession && cleanCustomerId.isNotEmpty) {
      final response = await _send(
        'POST',
        '/customers/$cleanCustomerId/payments',
        body: {
          'year': year,
          'month': month,
          'billAmount': safeBillAmount,
          'receivedAmount': safeReceivedAmount,
          'note': note ?? '',
          'receivedDate': safeDateIso,
        },
        showLoader: true,
        loaderMessage: 'Recording payment...',
      );
      if (response.statusCode >= 200 &&
          response.statusCode < 300 &&
          response.body.trim().isNotEmpty) {
        final decoded = jsonDecode(response.body);
        if (decoded != null && decoded is Map) {
          final serverMap = Map<String, dynamic>.from(decoded);
          await prefs.setString(key, jsonEncode(serverMap));
          notifyPaymentChanged(cleanCustomerId, year, month);
          return serverMap;
        }
      }
    }
    notifyPaymentChanged(cleanCustomerId, year, month);
    return paymentData;
  }

  /// Get a payment entry for a customer for a specific month.
  Future<Map<String, dynamic>?> getPaymentEntry({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _paymentKey(customerId, year, month);

    if (hasSession && customerId.isNotEmpty) {
      try {
        final response = await _send(
          'GET',
          '/customers/$customerId/payments?year=$year&month=$month',
        );
        if (response.statusCode == 200) {
          final trimmed = response.body.trim();
          if (trimmed.isEmpty || trimmed == 'null') {
            await prefs.remove(key);
            return null;
          }
          final decoded = jsonDecode(trimmed);
          if (decoded != null && decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            await prefs.setString(key, jsonEncode(map));
            return map;
          }
        }
      } catch (_) {
        // Fall back to local storage
      }
    }

    final data = prefs.getString(key);
    if (data == null) return null;
    try {
      return Map<String, dynamic>.from(jsonDecode(data) as Map);
    } catch (_) {
      return null;
    }
  }

  /// Delete a payment entry for a customer for a specific month.
  Future<void> deletePaymentEntry({
    required String customerId,
    required int year,
    required int month,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = _paymentKey(customerId, year, month);
    await prefs.remove(key);

    if (hasSession && customerId.isNotEmpty) {
      await _send(
        'DELETE',
        '/customers/$customerId/payments?year=$year&month=$month',
        showLoader: true,
        loaderMessage: 'Deleting payment...',
      );
    }
    notifyPaymentChanged(customerId, year, month);
  }

  Future<Map<String, dynamic>> checkAppVersion({
    String? currentVersion,
    int? buildNumber,
  }) async {
    final queryParams = <String, String>{};
    if (currentVersion != null) queryParams['currentVersion'] = currentVersion;
    if (buildNumber != null) queryParams['buildNumber'] = '$buildNumber';

    final query = queryParams.isEmpty ? '' : '?${Uri(queryParameters: queryParams).query}';
    final response = await _send(
      'GET',
      '/app/version$query',
      includeAuth: false,
      showLoader: false,
      timeout: const Duration(seconds: 45),
    );
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  String _message(int statusCode, String body) {
    try {
      final data = jsonDecode(body);
      if (data is Map) {
        final message = data['message'];
        if (message is List) return message.join(', ');
        if (message is String && message.isNotEmpty) {
          if (statusCode == 404 && message.startsWith('Cannot ')) {
            return 'Entry service is not deployed on the server yet.';
          }
          return message;
        }
      }
      return 'Request failed (HTTP $statusCode)';
    } catch (_) {
      return body.trim().isEmpty
          ? 'Request failed (HTTP $statusCode)'
          : body.trim();
    }
  }
}

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;
  @override
  String toString() => message;
}
