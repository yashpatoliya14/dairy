import 'package:dairy/app/theme.dart' show appTheme;
import 'package:flutter/material.dart';

/// The app's real theme (button sizes, cards, inputs) for widget tests.
/// Its DM Sans text theme comes from google_fonts, which tests cannot download; text would
/// fall back to the square test font and fake overflows, so tests use the default text theme
/// (the 'Roboto' family each test maps to the bundled Noto Sans).
ThemeData testAppTheme() => appTheme('en').copyWith(textTheme: ThemeData.light().textTheme);
