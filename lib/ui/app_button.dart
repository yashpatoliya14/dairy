import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:dairy/ui/tokens.dart';

/// What a button is for. Use one [primary] per screen area; the rest are secondary.
enum AppButtonVariant {
  /// Solid green: the main action (Save, Pay now, Send).
  primary,

  /// Light green: an optional action next to the main one (Change plan, Add another).
  secondary,

  /// Green outline: a neutral alternative (Open in WhatsApp, Retry).
  outline,

  /// Solid red: destructive (Delete, Reset, Log out).
  danger,

  /// Text only: Cancel, Close, Skip.
  text,
}

enum AppButtonSize {
  small(38, 13.5, 16),
  medium(46, 14.5, 18),
  large(52, 16, 18);

  const AppButtonSize(this.height, this.fontSize, this.iconSize);
  final double height;
  final double fontSize;
  final double iconSize;
}

/// The app's one button. Same shape, sizes, colours, loading and disabled states everywhere.
///
/// ```dart
/// AppButton(label: 'Save customer', icon: Icons.check, onPressed: save, loading: busy)
/// AppButton.secondary(label: 'Change plan', trailing: Icons.chevron_right, onPressed: openPlans)
/// ```
class AppButton extends StatelessWidget {
  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = AppButtonVariant.primary,
    this.size = AppButtonSize.large,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = true,
  });

  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = AppButtonSize.large,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = true,
  }) : variant = AppButtonVariant.secondary;

  const AppButton.outline({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = AppButtonSize.large,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = true,
  }) : variant = AppButtonVariant.outline;

  const AppButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = AppButtonSize.large,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = true,
  }) : variant = AppButtonVariant.danger;

  const AppButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.size = AppButtonSize.medium,
    this.icon,
    this.trailing,
    this.loading = false,
    this.expand = false,
  }) : variant = AppButtonVariant.text;

  final String label;

  /// Null disables the button.
  final VoidCallback? onPressed;
  final AppButtonVariant variant;
  final AppButtonSize size;
  final IconData? icon;

  /// Icon after the label, e.g. a chevron for "go somewhere" rows.
  final IconData? trailing;

  /// Shows a spinner and ignores taps, keeping the button's size.
  final bool loading;

  /// Full width (default) or as wide as its content.
  final bool expand;

  (Color bg, Color fg, Color? border) _colors(bool enabled) {
    final (bg, fg, border) = switch (variant) {
      AppButtonVariant.primary => (AppColors.brand, Colors.white, null),
      AppButtonVariant.secondary => (AppColors.brandSoft, AppColors.brand, AppColors.brandBorder),
      AppButtonVariant.outline => (Colors.white, AppColors.brand, AppColors.brand),
      AppButtonVariant.danger => (AppColors.danger, Colors.white, null),
      AppButtonVariant.text => (Colors.transparent, AppColors.brand, null),
    };
    if (enabled) return (bg, fg, border);
    // Disabled keeps the shape but fades, so layouts never jump.
    return (
      bg == Colors.transparent ? bg : Color.alphaBlend(Colors.white.withValues(alpha: 0.55), bg),
      fg.withValues(alpha: variant == AppButtonVariant.primary || variant == AppButtonVariant.danger ? 0.9 : 0.45),
      border?.withValues(alpha: 0.45),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !loading;
    final (bg, fg, border) = _colors(onPressed != null);
    final radius = BorderRadius.circular(AppRadius.md);
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          SizedBox(
            width: size.iconSize,
            height: size.iconSize,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: fg),
          )
        else if (icon != null)
          Icon(icon, size: size.iconSize, color: fg),
        if (loading || icon != null) const SizedBox(width: AppSpace.sm),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: fg, fontSize: size.fontSize, fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: AppSpace.sm),
          Icon(trailing, size: size.iconSize, color: fg),
        ],
      ],
    );
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: bg,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: enabled
              ? () {
                  HapticFeedback.lightImpact();
                  onPressed!();
                }
              : null,
          child: Container(
            height: size.height,
            width: expand ? double.infinity : null,
            padding: EdgeInsets.symmetric(horizontal: variant == AppButtonVariant.text ? 12 : 18),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: border == null ? null : Border.all(color: border, width: 1.2),
            ),
            // Centring alignment would make the container fill the width; only full-width buttons want that.
            alignment: expand ? Alignment.center : null,
            child: content,
          ),
        ),
      ),
    );
  }
}
