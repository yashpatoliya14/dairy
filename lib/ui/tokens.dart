import 'package:flutter/material.dart';

/// Design tokens: the only place colours, corner radii, spacing and shadows are defined.
/// Screens and the shared components (AppButton, AppDialog, AppCard) read from here,
/// so the whole app keeps one look.
abstract final class AppColors {
  static const brand = Color(0xff2d7a55); // buttons, selected states, links
  static const brandDark = Color(0xff1b4d36); // app bar, nav bar, headers
  static const brandSoft = Color(0xffeaf5ee); // tonal buttons, selected tints
  static const brandBorder = Color(0xffcfe8da);

  static const ink = Color(0xff1f2937); // headings, main text
  static const ink2 = Color(0xff334155); // body text
  static const muted = Color(0xff64748b); // secondary text
  static const line = Color(0xffe2e8f0); // borders, dividers
  static const page = Color(0xfff1f5f9); // screen background
  static const surface = Colors.white; // cards, dialogs, sheets

  static const danger = Color(0xffdc2626);
  static const dangerSoft = Color(0xfffee2e2);
  static const warning = Color(0xffd97706);
  static const warningSoft = Color(0xfffef3c7);
  static const info = Color(0xff0284c7);
  static const infoSoft = Color(0xffe0f2fe);
  static const success = Color(0xff16a34a);
  static const successSoft = Color(0xffdcfce7);
}

abstract final class AppRadius {
  static const sm = 10.0; // chips, small inputs
  static const md = 14.0; // buttons, inputs
  static const lg = 18.0; // cards
  static const xl = 24.0; // dialogs, bottom sheets
}

abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
}

abstract final class AppShadow {
  static const card = [BoxShadow(color: Color(0x0f000000), blurRadius: 12, offset: Offset(0, 4))];
  static const raised = [BoxShadow(color: Color(0x1a000000), blurRadius: 18, offset: Offset(0, 6))];
}

/// Colour pair for status accents (icon badges, pills, banners).
enum AppTone {
  brand(AppColors.brand, AppColors.brandSoft),
  success(AppColors.success, AppColors.successSoft),
  warning(AppColors.warning, AppColors.warningSoft),
  danger(AppColors.danger, AppColors.dangerSoft),
  info(AppColors.info, AppColors.infoSoft);

  const AppTone(this.color, this.soft);
  final Color color;
  final Color soft;
}
