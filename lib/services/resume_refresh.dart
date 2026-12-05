import 'package:flutter/widgets.dart';

/// Tells open screens to reload when the user comes back to the app after a while
/// (another app, home screen), so they never show stale data.
abstract final class ResumeRefresh {
  /// Shorter trips (a quick look at WhatsApp) keep what is on screen.
  static const minAway = Duration(seconds: 30);

  /// Increments on each qualifying return; screens listen to it.
  static final ticks = ValueNotifier<int>(0);

  /// True while a payment page (Razorpay) has the app in the background: no reload mid-payment.
  static bool paymentInProgress = false;

  /// Called by AppController when the app is resumed after being away for [away].
  static void appResumed(Duration away) {
    if (away < minAway || paymentInProgress) return;
    ticks.value++;
  }
}

/// For pushed screens (bill, customer details, plans): [onAppResumed] runs when the user returns
/// to the app and this screen is the one on top.
mixin ResumeRefreshMixin<T extends StatefulWidget> on State<T> {
  /// Reload this screen's data quietly (keep what is shown until the new data arrives).
  void onAppResumed();

  void _onTick() {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) onAppResumed();
  }

  @override
  void initState() {
    super.initState();
    ResumeRefresh.ticks.addListener(_onTick);
  }

  @override
  void dispose() {
    ResumeRefresh.ticks.removeListener(_onTick);
    super.dispose();
  }
}
