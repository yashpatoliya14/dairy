import 'dart:async';

import 'package:flutter/material.dart';

/// The app's navigator; `MaterialApp` (and widget tests) attach it, so code without a
/// `BuildContext` (services, sheets that closed) can still navigate and show messages.
final navigatorKey = GlobalKey<NavigatorState>();

DateTime _lastOpen = DateTime(0);

/// Lets the next [openPage] through at once (tests open pages faster than a person taps).
@visibleForTesting
void resetOpenPageGuard() => _lastOpen = DateTime(0);

/// Opens a page, every time. A second tap within 400 ms (double tap) is ignored.
Future<T?> openPage<T>(Widget Function() page, {String? name}) async {
  final now = DateTime.now();
  if (now.difference(_lastOpen) < const Duration(milliseconds: 400)) return null;
  _lastOpen = now;
  return navigatorKey.currentState?.push<T>(
    MaterialPageRoute(builder: (_) => page(), settings: RouteSettings(name: name)),
  );
}

/// Replaces every open page with [page] (login, logout, finished setup). Returns at once:
/// the route's own future only ends when it is popped, which a root page never is.
void replaceAllPages(Widget Function() page, {String? name}) {
  navigatorKey.currentState?.pushAndRemoveUntil<void>(
    MaterialPageRoute(builder: (_) => page(), settings: RouteSettings(name: name)),
    (_) => false,
  );
}

/// Name given to the top page by [openPage] / [replaceAllPages], or null.
String? currentPageName() {
  String? name;
  navigatorKey.currentState?.popUntil((route) {
    name = route.settings.name;
    return true; // only looks: pops nothing
  });
  return name;
}

/// Closes the top page or dialog with [result].
void closePage<T>([T? result]) {
  final nav = navigatorKey.currentState;
  if (nav != null && nav.canPop()) nav.pop<T>(result);
}

OverlayEntry? _snack;

/// A message card with a bold [title] over [message], at the bottom ([top] for the top).
/// Drawn in the navigator's overlay, so it shows above open sheets and dialogs too.
/// Tap it to close it early.
void showSnack(
  String title,
  String message, {
  Color? backgroundColor,
  Color? textColor,
  Duration duration = const Duration(seconds: 3),
  EdgeInsets? margin,
  bool top = false,
}) {
  final overlay = navigatorKey.currentState?.overlay;
  if (overlay == null) return;
  hideSnack();
  final entry = OverlayEntry(
    builder: (context) => _SnackCard(
      title: title,
      message: message,
      background: backgroundColor ?? const Color(0xff1e293b),
      foreground: textColor ?? Colors.white,
      margin: margin ?? const EdgeInsets.all(12),
      top: top,
      duration: duration,
    ),
  );
  _snack = entry;
  overlay.insert(entry);
}

/// Closes the message shown by [showSnack], if any.
void hideSnack() {
  final entry = _snack;
  _snack = null;
  // Not mounted: its overlay is already gone (the app or a test tore the tree down).
  if (entry != null && entry.mounted) entry.remove();
}

/// The card closes itself after [duration]; the timer lives and dies with the card.
class _SnackCard extends StatefulWidget {
  const _SnackCard({
    required this.title,
    required this.message,
    required this.background,
    required this.foreground,
    required this.margin,
    required this.top,
    required this.duration,
  });

  final String title;
  final String message;
  final Color background;
  final Color foreground;
  final EdgeInsets margin;
  final bool top;
  final Duration duration;

  @override
  State<_SnackCard> createState() => _SnackCardState();
}

class _SnackCardState extends State<_SnackCard> {
  // A newer message removes this card (and so cancels this timer) first, so when it fires
  // this card is the one showing.
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.duration, hideSnack);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title, message = widget.message, top = widget.top;
    final background = widget.background, foreground = widget.foreground, margin = widget.margin;
    final card = SafeArea(
      child: Padding(
        padding: margin,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 200),
          builder: (context, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(offset: Offset(0, (top ? -16 : 16) * (1 - t)), child: child),
          ),
          child: Semantics(
            liveRegion: true,
            child: Material(
              color: background,
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: hideSnack,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title.isNotEmpty)
                        Text(title, style: TextStyle(color: foreground, fontWeight: FontWeight.w800, fontSize: 14)),
                      if (message.isNotEmpty)
                        Text(message, style: TextStyle(color: foreground, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Positioned(left: 0, right: 0, top: top ? 0 : null, bottom: top ? null : 0, child: card);
  }
}
