import 'dart:async';

import 'package:dairy/app/providers.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file: each test starts with fresh providers and no double-tap guard.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    resetAppContainer();
    resetOpenPageGuard();
  });
  await testMain();
}
