import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/app_update/app_update_service.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/ui/saved_tick.dart';
import 'package:dairy/features/dashboard/state/dashboard_controller.dart';

bool get _isFlutterTest => !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

class AppController extends GetxController with WidgetsBindingObserver {
  AppController(
    this.api, {
    this.authPageBuilder,
    AppUpdateService? updateService,
  }) : updateService = updateService ?? AppUpdateService(api: api);

  final ApiService api;
  final Widget Function(ApiService api)? authPageBuilder;
  final AppUpdateService updateService;
  final ready = false.obs;

  /// Bottom bar tab order as page ids: 0 Dashboard, 1 Customers, 2 Messages, 3 Settings.
  final navOrder = <int>[0, 1, 2, 3].obs;
  static const _navOrderKey = 'bottom_nav_order';

  Timer? _sessionCheckTimer;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  bool _isRedirecting = false;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    api.onSessionExpired = handleSessionExpired;
    api.rejectedEntry.addListener(_showRejectedEntry);
    _restoreSession();
    _loadNavOrder();

    // Periodically verify session validity when running in production
    if (!_isFlutterTest) {
      // Send entries saved offline as soon as the network is back; the 15 s retry stays as a fallback.
      _networkSub = Connectivity().onConnectivityChanged.listen((result) {
        if (!result.contains(ConnectivityResult.none)) unawaited(api.flushOutbox());
      });
      // Resume, startup and every 401 already catch expiry; this is only a backstop.
      _sessionCheckTimer = Timer.periodic(const Duration(minutes: 5), (_) {
        checkSessionValidity(remote: true);
      });

      // Startup, resume and each dashboard load also check, so updates still land instantly.
      updateService.startPeriodicBackgroundChecks(
        interval: const Duration(minutes: 5),
      );
    }
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _sessionCheckTimer?.cancel();
    _networkSub?.cancel();
    updateService.stopPeriodicChecks();
    super.onClose();
  }

  DateTime? _backgroundSince;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _backgroundSince ??= DateTime.now();
    }
    if (state == AppLifecycleState.resumed) {
      final since = _backgroundSince;
      _backgroundSince = null;
      // The open screen reloads itself (only after a real trip away, never mid-payment).
      if (since != null && api.hasSession) ResumeRefresh.appResumed(DateTime.now().difference(since));
      checkSessionValidity(remote: true);
      // Pick up changes made elsewhere (other phone, web app) while we were in the background.
      unawaited(api.prefetchMonthBundle());
      unawaited(api.flushOutbox());
      if (api.hasSession && Get.isRegistered<DashboardController>()) {
        unawaited(Get.find<DashboardController>().load());
      }
      if (!_isFlutterTest) {
        updateService.checkForUpdate(silent: true);
      }
    }
  }

  Future<void> _loadNavOrder() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_navOrderKey)?.map(int.tryParse).toList();
      // Only accept a full permutation of the 4 pages; anything else keeps the default.
      if (saved != null &&
          saved.length == 4 &&
          {0, 1, 2, 3}.containsAll(saved) &&
          saved.toSet().length == 4) {
        navOrder.assignAll(saved.cast<int>());
      }
    } catch (_) {}
  }

  Future<void> setNavOrder(List<int> order) async {
    navOrder.assignAll(order);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_navOrderKey, order.map((e) => '$e').toList());
  }

  Future<void> checkSessionValidity({bool remote = false}) async {
    if (!ready.value || !api.hasSession || _isRedirecting) return;
    if (api.isTokenExpired) {
      handleSessionExpired(reason: 'Session expired. Please log in again.');
      return;
    }
    if (remote && !_isFlutterTest) {
      try {
        await api.getProfile();
      } catch (_) {
        // If 401 Unauthorized, api.onSessionExpired is invoked automatically by ApiService._send.
        // Network/offline failures are safely ignored so offline collection continues smoothly.
      }
    }
  }

  Future<void> checkForUpdatesManual() async {
    await updateService.checkForUpdate(silent: false);
  }

  Future<void> handleSessionExpired({String? reason}) async {
    if (_isRedirecting) return;
    _isRedirecting = true;

    try {
      DairyMilkLoadingService.reset();
      await api.logout();
      await DashboardController.clearCache();
      try {
        if (Get.isRegistered<DashboardController>()) {
          Get.delete<DashboardController>();
        }
      } catch (_) {}

      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Redirect to login screen
        if (authPageBuilder != null) {
          Get.offAll(() => authPageBuilder!(api));
        } else {
          Get.offAllNamed('/auth');
        }

        final isDeactivated =
            reason?.toLowerCase().contains('deactivated') == true;
        final title =
            isDeactivated ? 'Account Deactivated' : 'Session Expired';

        Get.snackbar(
          T.t(title),
          T.t(reason ?? 'Your session has expired. Please log in again.'),
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.all(16),
          duration: const Duration(seconds: 5),
        );
      });
    } finally {
      Future.delayed(const Duration(seconds: 2), () {
        _isRedirecting = false;
      });
    }
  }

  void _showRejectedEntry() {
    final message = api.rejectedEntry.value;
    if (message == null) return;
    api.rejectedEntry.value = null;
    notSavedBuzz();
    Get.snackbar(
      T.t('Milk entry not saved'),
      message,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.all(16),
      duration: const Duration(seconds: 8),
    );
  }

  Future<void> _restoreSession() async {
    try {
      await api.loadSession();
      unawaited(api.flushOutbox()); // entries saved while offline last time
    } catch (_) {
      // Graceful fallback so app always loads even if stored session is unreadable
    } finally {
      ready.value = true;
    }
    // No splash: the home/dashboard Obx swaps to AppUpdateScreen as soon as this lands.
    if (!_isFlutterTest) {
      unawaited(updateService.checkForUpdate(silent: true));
    }
  }
}
