import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:get/get.dart';

import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/services/resume_refresh.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/app_update/app_update_provider.dart';
import 'package:dairy/features/app_update/app_update_service.dart';
import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';
import 'package:dairy/ui/saved_tick.dart';
import 'package:dairy/features/dashboard/state/dashboard_controller.dart';

bool get _isFlutterTest => !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// True once the stored session is read (the app shows a blank screen only until then).
final appSessionProvider = NotifierProvider<AppSession, bool>(AppSession.new);

/// App-wide session work: restores the login, logs out on expiry, syncs offline entries when the
/// network is back, and reloads after the app was in the background.
class AppSession extends Notifier<bool> with WidgetsBindingObserver {
  // Read once in build(): Riverpod forbids ref.read inside onDispose.
  late ApiService api;
  late AppUpdateService updateService;

  Timer? _sessionCheckTimer;
  StreamSubscription<List<ConnectivityResult>>? _networkSub;
  bool _isRedirecting = false;

  @override
  bool build() {
    api = ref.read(apiProvider);
    updateService = ref.read(appUpdateServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    api.onSessionExpired = handleSessionExpired;
    api.rejectedEntry.addListener(_showRejectedEntry);
    ref.onDispose(_dispose);
    unawaited(_restoreSession());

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
    return false;
  }

  void _dispose() {
    WidgetsBinding.instance.removeObserver(this);
    api.rejectedEntry.removeListener(_showRejectedEntry);
    _sessionCheckTimer?.cancel();
    _networkSub?.cancel();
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

  Future<void> checkSessionValidity({bool remote = false}) async {
    if (!state || !api.hasSession || _isRedirecting) return;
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
        Get.offAll(() => AuthPage(api: api));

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
      state = true;
    }
    // No splash: the home/dashboard Obx swaps to AppUpdateScreen as soon as this lands.
    if (!_isFlutterTest) {
      unawaited(updateService.checkForUpdate(silent: true));
    }
  }
}
