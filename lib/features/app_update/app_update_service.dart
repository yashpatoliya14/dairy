import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:ota_update/ota_update.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:dairy/features/app_update/screens/app_update_screen.dart';

class AppVersionInfo {
  const AppVersionInfo({
    required this.latestVersion,
    required this.buildNumber,
    required this.minSupportedVersion,
    required this.forceUpdate,
    required this.title,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.apkSize,
    required this.publishedAt,
    required this.isUpdateAvailable,
    required this.mustForceUpdate,
  });

  factory AppVersionInfo.fromJson(Map<String, dynamic> json, {
    required String currentVersion,
    required int currentBuild,
  }) {
    final latestVer = '${json['latestVersion'] ?? '1.0.0'}'.trim();
    final buildNum = (json['buildNumber'] as num?)?.toInt() ?? 1;
    final minVer = '${json['minSupportedVersion'] ?? latestVer}'.trim();
    final serverForce = json['forceUpdate'] == true;

    // Compare versions locally as well to be 100% resilient
    final isOutdatedVer = compareVersions(latestVer, currentVersion) > 0;
    final isOutdatedBuild = buildNum > currentBuild;
    final updateAvailable = json['isUpdateAvailable'] == true || isOutdatedVer || isOutdatedBuild;

    final isBelowMinVer = compareVersions(minVer, currentVersion) > 0;
    final force = updateAvailable && (serverForce || json['mustForceUpdate'] == true || isBelowMinVer);

    return AppVersionInfo(
      latestVersion: latestVer,
      buildNumber: buildNum,
      minSupportedVersion: minVer,
      forceUpdate: serverForce,
      title: '${json['title'] ?? 'New Version Available! 🚀'}',
      releaseNotes: '${json['releaseNotes'] ?? 'Bug fixes and performance improvements.'}',
      downloadUrl: '${json['downloadUrl'] ?? '/app/download-latest'}',
      apkSize: '${json['apkSize'] ?? '59.7 MB'}',
      publishedAt: '${json['publishedAt'] ?? ''}',
      isUpdateAvailable: updateAvailable,
      mustForceUpdate: force,
    );
  }

  final String latestVersion;
  final int buildNumber;
  final String minSupportedVersion;
  final bool forceUpdate;
  final String title;
  final String releaseNotes;
  final String downloadUrl;
  final String apkSize;
  final String publishedAt;
  final bool isUpdateAvailable;
  final bool mustForceUpdate;

  static int compareVersions(String v1, String v2) {
    final p1 = v1.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final p2 = v2.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final len = p1.length > p2.length ? p1.length : p2.length;

    for (var i = 0; i < len; i++) {
      final a = i < p1.length ? p1[i] : 0;
      final b = i < p2.length ? p2[i] : 0;
      if (a > b) return 1;
      if (a < b) return -1;
    }
    return 0;
  }
}

class AppUpdateService {
  AppUpdateService({required this.api});

  final ApiService api;

  // The client installed version and build number
  static const String currentVersion = '1.1.45';
  static const int currentBuildNumber = 107;

  /// Play Store build: updates go through Play, never an in-app APK install (Play policy).
  static const bool isPlayStore = bool.fromEnvironment('PLAY_STORE');

  /// OTA (version check, update screen, in-app APK install) runs only in the Dev app (built with
  /// API_BASE_URL). Prod builds never check for or install updates; they update through the store.
  static const bool otaEnabled = bool.hasEnvironment('API_BASE_URL');
  static const String playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.dairydesk.app';

  Timer? _checkTimer;
  Future<AppVersionInfo?>? _inFlightCheck;

  final ValueNotifier<AppVersionInfo?> latestInfo = ValueNotifier(null);
  final ValueNotifier<bool> hasUpdate = ValueNotifier(false);

  /// '' (not started), 'downloading', 'installing' (Android installer shown) or 'error'.
  final ValueNotifier<String> downloadStatus = ValueNotifier('');
  final ValueNotifier<int> downloadProgress = ValueNotifier(0);
  StreamSubscription<OtaEvent>? _otaSub;

  /// Downloads the new APK inside the app and opens Android's installer when done.
  /// Auto-starts once per session; [force] re-runs it (Install / Retry button).
  void startAutoUpdate(AppVersionInfo info, {bool force = false}) {
    if (!otaEnabled || isPlayStore || kIsWeb || !Platform.isAndroid || _otaSub != null) return;
    if (!force && downloadStatus.value.isNotEmpty) return;
    downloadStatus.value = 'downloading';
    downloadProgress.value = 0;
    // New OtaUpdate() each run: the plugin caches its stream, so a reused instance never restarts.
    _otaSub = OtaUpdate()
        .execute(
          resolveDownloadUrl(info.downloadUrl),
          destinationFilename: 'DairyDesk_${info.latestVersion}.apk',
        )
        .listen(
          (event) {
            switch (event.status) {
              case OtaStatus.DOWNLOADING:
                downloadProgress.value =
                    int.tryParse(event.value ?? '') ?? downloadProgress.value;
              case OtaStatus.INSTALLING:
              case OtaStatus.INSTALLATION_DONE:
                downloadStatus.value = 'installing';
              default:
                developer.log('OTA failed: ${event.status} ${event.value}', name: 'AppUpdateService');
                downloadStatus.value = 'error';
                // The plugin may keep the stream open after an error; free it so Retry can restart.
                _otaSub?.cancel();
                _otaSub = null;
            }
          },
          onError: (Object e) {
            developer.log('OTA error: $e', name: 'AppUpdateService');
            downloadStatus.value = 'error';
            _otaSub = null;
          },
          onDone: () => _otaSub = null,
        );
  }

  /// Trigger an update check. If update is detected, redirects directly to AppUpdateScreen.
  Future<AppVersionInfo?> checkForUpdate({
    bool silent = true,
  }) async {
    if (kIsWeb || !otaEnabled) return null;
    if (_inFlightCheck != null) {
      return _inFlightCheck;
    }

    final completer = Completer<AppVersionInfo?>();
    _inFlightCheck = completer.future;

    try {
      final res = await api.checkAppVersion(
        currentVersion: currentVersion,
        buildNumber: currentBuildNumber,
      );

      final info = AppVersionInfo.fromJson(
        res,
        currentVersion: currentVersion,
        currentBuild: currentBuildNumber,
      );

      latestInfo.value = info;
      hasUpdate.value = info.isUpdateAvailable;

      if (info.isUpdateAvailable) {
        navigateToUpdateScreen(info);
      }

      completer.complete(info);
      return info;
    } catch (e, stack) {
      developer.log('Update check error: $e', name: 'AppUpdateService', error: e, stackTrace: stack);
      completer.complete(null);
      return null;
    } finally {
      _inFlightCheck = null;
    }
  }

  /// Start background interval checks (e.g. every 1 minute)
  void startPeriodicBackgroundChecks({
    Duration interval = const Duration(minutes: 1),
  }) {
    if (!otaEnabled) return;
    _checkTimer?.cancel();
    _checkTimer = Timer.periodic(interval, (_) {
      checkForUpdate(silent: true);
    });
  }

  void stopPeriodicChecks() {
    _checkTimer?.cancel();
    _checkTimer = null;
  }

  /// Replaces the current navigation stack completely with AppUpdateScreen.
  /// The user cannot access the dashboard or any other screen until they update.
  void navigateToUpdateScreen(AppVersionInfo info) {
    if (!otaEnabled) return;
    hasUpdate.value = true;
    latestInfo.value = info;
    startAutoUpdate(info);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (currentPageName() == '/AppUpdateScreen') return;
      replaceAllPages(
        () => AppUpdateScreen(
          info: info,
          updateService: this,
        ),
        name: '/AppUpdateScreen',
      );
    });
  }

  /// Resolves a relative download URL against the API baseUrl.
  String resolveDownloadUrl(String url) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('/')) return trimmed;
    return '${api.baseUrl.replaceAll(RegExp(r'/+$'), '')}$trimmed';
  }

  /// Opens the APK link in the browser (fallback when the in-app download fails).
  Future<bool> launchDownloadUrl(String url) async {
    final uri = Uri.parse(isPlayStore ? playStoreUrl : resolveDownloadUrl(url));
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (launched) return true;
      return await launchUrl(uri, mode: LaunchMode.platformDefault);
    } catch (e) {
      try {
        return await launchUrl(uri, mode: LaunchMode.platformDefault);
      } catch (_) {
        return false;
      }
    }
  }
}
