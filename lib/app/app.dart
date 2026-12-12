import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:async';

import 'package:dairy/app/app_session.dart';
import 'package:dairy/core/api/api_provider.dart';
import 'package:dairy/features/app_update/app_update_provider.dart';
import 'package:dairy/app/providers.dart';
import 'package:dairy/features/dashboard/state/dashboard_notifier.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/app_update/screens/app_update_screen.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/features/auth/screens/google_setup_page.dart';
import 'package:dairy/features/auth/screens/milk_defaults_setup_page.dart';
import 'package:dairy/app/theme.dart';
import 'package:dairy/app/home_shell.dart';
import 'package:dairy/ui/app_nav.dart';

class DairyApp extends ConsumerWidget {
  const DairyApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final api = ref.watch(apiProvider);
    final ready = ref.watch(appSessionProvider);
    final updateService = ref.watch(appUpdateServiceProvider);
    final currentLang = ref.watch(languageProvider);
    return MaterialApp(
      title: 'Dairy Desk',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: appTheme(currentLang),
      // Text scale capped at 1.3x, the size test/responsive_test.dart verifies on a 320dp phone.
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: DairyMilkOverlay(child: child ?? const SizedBox.shrink()),
      ),
      home: ListenableBuilder(
        listenable: Listenable.merge([updateService.latestInfo, updateService.hasUpdate]),
        builder: (context, _) {
          // Only blank for the instant it takes to read the stored session.
          if (!ready) return const Scaffold();
          final latest = updateService.latestInfo.value;
          if (updateService.hasUpdate.value && latest != null) {
            return AppUpdateScreen(
              info: latest,
              updateService: updateService,
            );
          }
          if (!api.hasSession) return AuthPage(api: api);
          // Signed in but the sign-up was left unfinished: continue where it stopped.
          final pending = api.pendingSetup;
          return switch (pending?['step']) {
            'profile' => GoogleSetupPage(
                api: api,
                firstName: '${pending!['firstName'] ?? ''}',
                lastName: '${pending['lastName'] ?? ''}',
              ),
            'defaults' => MilkDefaultsSetupPage(api: api),
            _ => Dashboard(api: api),
          };
        },
      ),
    );
  }
}

/// Loads the dashboard data (up to 8 s), then replaces every screen with the dashboard.
Future<void> openDashboard(ApiService api) async {
  final dash = appContainer.read(dashboardProvider.notifier);
  unawaited(dash.start());
  await dash.load().timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );
  replaceAllPages(() => Dashboard(api: api));
}
