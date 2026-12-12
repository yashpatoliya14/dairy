import 'package:flutter/foundation.dart'
    show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'dart:async';

import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/core/services/notification_service.dart';

import 'package:dairy/app/app.dart';
import 'package:dairy/app/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Portrait on phones only. Tablets and foldables may rotate and resize (Play: large-screen support;
  // Android 16 ignores orientation locks there anyway).
  final view = WidgetsBinding.instance.platformDispatcher.views.firstOrNull;
  final shortestSide = view == null
      ? 0.0
      : (view.physicalSize / view.devicePixelRatio).shortestSide;
  if (shortestSide < 600) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }
  // Draw behind the status and navigation bars (Android 15 default); screens pad with SafeArea.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  try {
    await NotificationService.instance.initialize();
    await NotificationService.instance.requestPermissions();
  } catch (e) {
    debugPrint('NotificationService init error: $e');
  }
  // Release builds draw a widget that failed to build as an empty grey box ("blank screen").
  // Show what failed instead, so the user can go back and send us a screenshot.
  if (kReleaseMode) {
    ErrorWidget.builder = (details) => Material(
      color: Colors.white,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.circleAlert, color: Colors.red, size: 40),
              const SizedBox(height: 12),
              Text(
                T.t(
                  'Something went wrong on this screen. Go back and try again.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                details.exceptionAsString(),
                textAlign: TextAlign.center,
                maxLines: 6,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
  runApp(UncontrolledProviderScope(container: appContainer, child: const DairyApp()));
}
