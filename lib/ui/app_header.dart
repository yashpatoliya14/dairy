import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// App bar title used on every screen: the app logo, then the page title (or a custom
/// [child], e.g. a title with a subtitle). Colours and sizes come from the app bar theme.
///
/// ```dart
/// AppBar(title: AppHeaderTitle(title: T.t('Customers')))
/// ```
class AppHeaderTitle extends StatelessWidget {
  const AppHeaderTitle({super.key, this.title, this.child})
      : assert(title != null || child != null);

  final String? title;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppLogo(),
          const SizedBox(width: 12),
          Flexible(
            child: child ??
                Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      );
}

/// The app's own logo, the same mark as the launcher icon: every header and the login screen.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.3),
            border: Border.all(color: Colors.white.withValues(alpha: 0.28), width: 1.5),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(size * 0.3 - 1.5),
            child: SvgPicture.asset('assets/dairy_management_icon.svg', fit: BoxFit.cover),
          ),
        ),
      );
}
