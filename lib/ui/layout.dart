import 'package:flutter/material.dart';




EdgeInsets pagePadding(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  final horizontal = width >= 600 ? 32.0 : (width < 360 ? 12.0 : 16.0);
  return EdgeInsets.symmetric(horizontal: horizontal, vertical: 16);
}
