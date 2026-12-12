import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/app_update/app_update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final service = AppUpdateService(api: ApiService(baseUrl: 'https://api.example.com/'));

  test('relative download URL resolves against the API base', () {
    expect(service.resolveDownloadUrl(' /app/download-latest '),
        'https://api.example.com/app/download-latest');
  });

  test('absolute download URL is kept', () {
    const url = 'https://github.com/o/r/releases/download/v1/a.apk';
    expect(service.resolveDownloadUrl(url), url);
  });

  test('auto update is a no-op off Android (test host)', () {
    final info = AppVersionInfo.fromJson(
      {'latestVersion': '9.9.9', 'buildNumber': 999},
      currentVersion: AppUpdateService.currentVersion,
      currentBuild: AppUpdateService.currentBuildNumber,
    );
    service.startAutoUpdate(info);
    expect(service.downloadStatus.value, '');
  });

  test('prod build (no API_BASE_URL) never checks or shows the update screen', () async {
    expect(AppUpdateService.otaEnabled, isFalse);
    expect(await service.checkForUpdate(), isNull);
    service.navigateToUpdateScreen(AppVersionInfo.fromJson(
      {'latestVersion': '9.9.9', 'buildNumber': 999},
      currentVersion: AppUpdateService.currentVersion,
      currentBuild: AppUpdateService.currentBuildNumber,
    ));
    expect(service.hasUpdate.value, isFalse);
  });
}
