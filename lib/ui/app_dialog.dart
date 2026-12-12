import 'package:flutter/material.dart';

import 'package:dairy/ui/app_button.dart';
import 'package:dairy/ui/tokens.dart';

/// The app's one dialog: a toned icon badge, title, message or custom content, and AppButton actions.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.message,
    this.content,
    this.icon,
    this.tone = AppTone.brand,
    this.actions = const [],
  });

  final String title;
  final String? message;

  /// Anything else (a form, a list of options) under the message.
  final Widget? content;
  final IconData? icon;
  final AppTone tone;

  /// Usually [AppButton]s; two are laid side by side, more are stacked.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.xl)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (icon != null) ...[
                Center(
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: tone.soft, shape: BoxShape.circle),
                    child: Icon(icon, color: tone.color, size: 28),
                  ),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              Text(
                title,
                textAlign: icon != null ? TextAlign.center : TextAlign.start,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
              if (message != null) ...[
                const SizedBox(height: AppSpace.sm),
                Text(
                  message!,
                  textAlign: icon != null ? TextAlign.center : TextAlign.start,
                  style: const TextStyle(fontSize: 14, color: AppColors.muted, height: 1.4),
                ),
              ],
              if (content != null) ...[
                const SizedBox(height: AppSpace.lg),
                Flexible(child: SingleChildScrollView(child: content!)),
              ],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: AppSpace.xl - 4),
                if (actions.length == 2)
                  Row(children: [
                    Expanded(child: actions[0]),
                    const SizedBox(width: AppSpace.md),
                    Expanded(child: actions[1]),
                  ])
                else
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppSpace.sm),
                    actions[i],
                  ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows [dialog] with the app's fade-and-scale entrance.
Future<T?> showAppDialog<T>(BuildContext context, Widget dialog, {bool dismissible = true}) =>
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black54,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, _, _) => dialog,
      transitionBuilder: (context, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(scale: Tween(begin: 0.92, end: 1.0).animate(curved), child: child),
        );
      },
    );

/// Yes/no question. Returns true only when the user confirms.
Future<bool> showAppConfirm(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  required String cancelLabel,
  IconData? icon,
  bool danger = false,
}) async {
  final ok = await showAppDialog<bool>(
    context,
    Builder(
      builder: (ctx) => AppDialog(
        title: title,
        message: message,
        icon: icon,
        tone: danger ? AppTone.danger : AppTone.brand,
        actions: [
          AppButton.outline(
            label: cancelLabel,
            size: AppButtonSize.medium,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          AppButton(
            label: confirmLabel,
            size: AppButtonSize.medium,
            variant: danger ? AppButtonVariant.danger : AppButtonVariant.primary,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}
