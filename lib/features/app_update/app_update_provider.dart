import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/app_update/app_update_service.dart';

/// Version checks and the in-app update (Dev app only); one per app.
final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  final service = AppUpdateService(api: ref.watch(apiProvider));
  ref.onDispose(service.stopPeriodicChecks);
  return service;
});
