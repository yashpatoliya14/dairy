import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:dairy/core/l10n/app_language.dart';

/// Vibration plus a green tick that pops in and fades out (~0.9 s) after a save.
/// It ignores touches, so the next entry can start while it plays.
void showSavedTick(BuildContext context) {
  HapticFeedback.mediumImpact();
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => IgnorePointer(
      child: Center(
        child: Semantics(
          liveRegion: true,
          label: T.t('Saved'),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 900),
            onEnd: entry.remove,
            builder: (_, t, child) {
              final scale = reduceMotion ? 1.0 : Curves.elasticOut.transform((t / 0.55).clamp(0.0, 1.0));
              final fade = t < 0.7 ? 1.0 : 1 - (t - 0.7) / 0.3;
              return Opacity(opacity: fade, child: Transform.scale(scale: scale, child: child));
            },
            child: Container(
              width: 88,
              height: 88,
              decoration: const BoxDecoration(
                color: Color(0xff2d7a55),
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 16, offset: Offset(0, 6))],
              ),
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 56),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
}

/// Two strong pulses, clearly unlike the single save buzz, so the user knows
/// without looking that the entry did not reach the server.
void notSavedBuzz() {
  HapticFeedback.heavyImpact();
  Future.delayed(const Duration(milliseconds: 180), HapticFeedback.heavyImpact);
}
