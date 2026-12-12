import 'package:flutter/material.dart';

import 'package:dairy/ui/tokens.dart';

/// The app's one card: white, rounded, thin border, soft shadow. Optional tap and selected state.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.onTap,
    this.selected = false,
    this.color = AppColors.surface,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Green border and glow, for a picked option.
  final bool selected;
  final Color color;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AppRadius.lg);
    return Padding(
      padding: margin,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: color,
          borderRadius: radius,
          border: Border.all(color: selected ? AppColors.brand : AppColors.line, width: selected ? 2 : 1),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x262d7a55), blurRadius: 18, offset: Offset(0, 6))]
              : AppShadow.card,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A card with a titled header (icon badge + title, optional trailing) above its content.
class AppSectionCard extends StatelessWidget {
  const AppSectionCard({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.tone = AppTone.brand,
    this.trailing,
    this.margin = EdgeInsets.zero,
  });

  final String title;
  final Widget child;
  final IconData? icon;
  final AppTone tone;
  final Widget? trailing;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => AppCard(
        margin: margin,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              if (icon != null) ...[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: tone.soft, borderRadius: BorderRadius.circular(AppRadius.sm)),
                  child: Icon(icon, size: 18, color: tone.color),
                ),
                const SizedBox(width: AppSpace.md),
              ],
              Expanded(
                child: Text(title,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: AppColors.ink)),
              ),
              ?trailing,
            ]),
            const SizedBox(height: AppSpace.md),
            child,
          ],
        ),
      );
}
