import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'dart:async';

import 'package:dairy/app/app_controller.dart';
import 'package:dairy/features/dashboard/state/dashboard_controller.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/features/app_update/screens/app_update_screen.dart';
import 'package:dairy/ui/dairy_milk_loader.dart';

import 'package:dairy/features/auth/screens/auth_page.dart';
import 'package:dairy/app/theme.dart';
import 'package:dairy/app/home_shell.dart';

class DairyApp extends StatelessWidget {
  const DairyApp({super.key});

  static final api = ApiService();

  @override
  Widget build(BuildContext context) {
    final appController = Get.put(
      AppController(api, authPageBuilder: (api) => AuthPage(api: api)),
      permanent: true,
    );
    final languageController = Get.put(
      AppLanguageController(),
      permanent: true,
    );
    return Obx(() {
      final currentLang = languageController.language.value;
      return GetMaterialApp(
        title: 'Dairy Desk',
        debugShowCheckedModeBanner: false,
        theme: appTheme(currentLang),
        defaultTransition: Transition.cupertino,
        // Text scale capped at 1.3x, the size test/responsive_test.dart verifies on a 320dp phone.
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: DairyMilkOverlay(child: child ?? const SizedBox.shrink()),
        ),
        getPages: [
          GetPage(
            name: '/auth',
            page: () => AuthPage(api: api),
          ),
          GetPage(
            name: '/dashboard',
            page: () => Dashboard(api: api),
          ),
        ],
        home: Obx(() {
          // Only blank for the instant it takes to read the stored session.
          if (!appController.ready.value) return const Scaffold();
          final latest = appController.updateService.latestInfo.value;
          if (appController.updateService.hasUpdate.value && latest != null) {
            return AppUpdateScreen(
              info: latest,
              updateService: appController.updateService,
            );
          }
          return appController.api.hasSession
              ? Dashboard(api: api)
              : AuthPage(api: api);
        }),
      );
    });
  }
}

/// Loads the dashboard data (up to 8 s), then replaces every screen with the dashboard.
Future<void> openDashboard(ApiService api) async {
  final dashCtrl = Get.isRegistered<DashboardController>()
      ? Get.find<DashboardController>()
      : Get.put(DashboardController(api));
  await dashCtrl.load().timeout(
    const Duration(seconds: 8),
    onTimeout: () => null,
  );
  Get.offAll(() => Dashboard(api: api));
}
