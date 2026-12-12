import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:dairy/ui/tokens.dart';

/// One row of [showAppMenu]: a tinted icon tile and a label. [danger] rows are red and sit
/// below a divider.
class AppMenuItem<T> {
  const AppMenuItem({
    required this.value,
    required this.icon,
    required this.label,
    this.color = AppColors.brand,
    this.danger = false,
  });

  final T value;
  final IconData icon;
  final String label;
  final Color color;
  final bool danger;
}

/// The app's pop-up menu, opened from the widget at [anchor] (a ⋮ button). It grows out of
/// the button, its rows slide in one after another, and it closes on a tap outside or Back.
/// Returns the chosen row's value, or null. Built only while open, so lists stay light.
Future<T?> showAppMenu<T>({
  required BuildContext anchor,
  required List<AppMenuItem<T>> items,
}) {
  final navigator = Navigator.of(anchor);
  final box = anchor.findRenderObject() as RenderBox?;
  final overlay = navigator.overlay?.context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return Future.value();
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset.zero, ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return navigator.push(_AppMenuRoute<T>(
    anchor: rect,
    items: items,
    barrierLabel: MaterialLocalizations.of(anchor).modalBarrierDismissLabel,
  ));
}

const _menuWidth = 236.0;
const _rowHeight = 48.0;
const _pad = 6.0;
const _dividerHeight = 9.0;

class _AppMenuRoute<T> extends PopupRoute<T> {
  _AppMenuRoute({required this.anchor, required this.items, required this.barrierLabel});

  final Rect anchor;
  final List<AppMenuItem<T>> items;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => const Color(0x1a0f172a);

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 240);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 140);

  /// Height of the menu at normal text size: decides whether it opens below or above the button.
  double get _height =>
      _pad * 2 + items.length * _rowHeight + (items.any((i) => i.danger) ? _dividerHeight : 0);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final media = MediaQuery.of(context);
    final below = anchor.bottom + _height + 12 <= media.size.height - media.padding.bottom;
    return CustomSingleChildLayout(
      delegate: _MenuLayout(anchor: anchor, below: below, padding: media.padding),
      child: _AppMenu<T>(items: items, animation: animation, below: below),
    );
  }
}

/// Right edge lined up with the button, just below it (or above, near the bottom of the screen),
/// always inside the screen.
class _MenuLayout extends SingleChildLayoutDelegate {
  _MenuLayout({required this.anchor, required this.below, required this.padding});

  final Rect anchor;
  final bool below;
  final EdgeInsets padding;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => BoxConstraints(
        maxWidth: math.min(_menuWidth, constraints.maxWidth - 24),
        maxHeight: constraints.maxHeight - padding.vertical - 24,
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = (anchor.right - child.width).clamp(12.0, math.max(12.0, size.width - child.width - 12));
    final y = below ? anchor.bottom + 4 : anchor.top - child.height - 4;
    final top = padding.top + 12;
    final bottom = size.height - padding.bottom - child.height - 12;
    return Offset(x.toDouble(), y.clamp(top, math.max(top, bottom)).toDouble());
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      anchor != old.anchor || below != old.below || padding != old.padding;
}

class _AppMenu<T> extends StatelessWidget {
  const _AppMenu({required this.items, required this.animation, required this.below});

  final List<AppMenuItem<T>> items;
  final Animation<double> animation;
  final bool below;

  @override
  Widget build(BuildContext context) {
    final grow = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.danger && i > 0) {
        rows.add(const Padding(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: AppColors.line)),
        ));
      }
      // Each row arrives a little after the one above it.
      final start = (0.15 + i * 0.07).clamp(0.0, 0.7);
      final rowIn = CurvedAnimation(
        parent: animation,
        curve: Interval(start, math.min(1.0, start + 0.45), curve: Curves.easeOutCubic),
      );
      rows.add(FadeTransition(
        opacity: rowIn,
        child: SlideTransition(
          position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(rowIn),
          child: _MenuRow<T>(item: item),
        ),
      ));
    }
    return FadeTransition(
      opacity: grow,
      child: ScaleTransition(
        alignment: below ? Alignment.topRight : Alignment.bottomRight,
        scale: Tween(begin: 0.86, end: 1.0).animate(grow),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            boxShadow: AppShadow.raised,
          ),
          child: Material(
            color: AppColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.lg),
              side: const BorderSide(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(_pad),
              child: Column(mainAxisSize: MainAxisSize.min, children: rows),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.item});

  final AppMenuItem<T> item;

  @override
  Widget build(BuildContext context) {
    final color = item.danger ? AppColors.danger : item.color;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).pop(item.value),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _rowHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(item.icon, size: 17, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                item.label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: item.danger ? AppColors.danger : AppColors.ink,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
