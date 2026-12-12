import 'package:flutter/material.dart';

import 'package:dairy/ui/tokens.dart';

/// App bar title used on every screen: a soft white icon badge, then the title (or a custom
/// [child], e.g. a title with a subtitle). Colours and sizes come from the app bar theme.
///
/// ```dart
/// AppBar(title: AppHeaderTitle(icon: LucideIcons.users, title: T.t('Customers')))
/// ```
class AppHeaderTitle extends StatelessWidget {
  const AppHeaderTitle({super.key, required this.icon, this.title, this.child})
      : assert(title != null || child != null);

  final IconData icon;
  final String? title;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Icon(icon, color: Colors.white, size: 20),
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: child ??
                Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
}
