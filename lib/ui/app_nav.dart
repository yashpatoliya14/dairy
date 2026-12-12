import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

DateTime _lastOpen = DateTime(0);

/// Lets the next [openPage] through at once (tests open pages faster than a person taps).
@visibleForTesting
void resetOpenPageGuard() => _lastOpen = DateTime(0);

/// Opens a page, every time. Get.to's preventDuplicates compares route names, and every
/// `() => SomePage(...)` has the same name, so a stale "current route" made taps open nothing.
/// A second tap within 400 ms (double tap) is ignored instead.
Future<T?> openPage<T>(Widget Function() page) async {
  final now = DateTime.now();
  if (now.difference(_lastOpen) < const Duration(milliseconds: 400)) return null;
  _lastOpen = now;
  return Get.to<T>(page, preventDuplicates: false);
}

/// Closes the top page or dialog with [result]. Get.back() only hides a visible snackbar and
/// leaves the page open, so a Save tapped while a snackbar showed seemed to do nothing.
void closePage<T>([T? result]) {
  final nav = Get.key.currentState;
  if (nav != null && nav.canPop()) nav.pop<T>(result);
}
