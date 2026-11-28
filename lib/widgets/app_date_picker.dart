import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/app_language.dart';

const _brand = Color(0xff2d7a55);
const _brandDark = Color(0xff1b4d36);

/// The app's calendar: same parameters as [showDatePicker], styled in the
/// app palette. Use it everywhere a date is picked so all calendars match.
Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  DatePickerMode initialDatePickerMode = DatePickerMode.day,
}) {
  final base = Theme.of(context);
  return showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    initialDatePickerMode: initialDatePickerMode,
    helpText: T.t('Select date'),
    cancelText: T.t('Cancel'),
    confirmText: T.t('Select'),
    builder: (context, child) => Theme(
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(
          primary: _brand,
          onPrimary: Colors.white,
          surface: Colors.white,
          onSurface: const Color(0xff1f2937),
        ),
        datePickerTheme: DatePickerThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 8,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          headerBackgroundColor: _brandDark,
          headerForegroundColor: Colors.white,
          headerHelpStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: .4),
          headerHeadlineStyle: GoogleFonts.spaceGrotesk(fontSize: 28, fontWeight: FontWeight.w700),
          weekdayStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey.shade500),
          dayStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          dayShape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          todayBorder: const BorderSide(color: _brand, width: 1.5),
          todayForegroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected) ? Colors.white : _brand,
          ),
          yearShape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          dividerColor: const Color(0xffe2e8f0),
          cancelButtonStyle: TextButton.styleFrom(
            foregroundColor: Colors.grey.shade700,
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
          ),
          confirmButtonStyle: TextButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: _brand,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      child: child!,
    ),
  );
}

/// Thin progress line shown under a date/month switcher while that period loads.
class DateSwitchProgressLine extends StatelessWidget {
  const DateSwitchProgressLine({super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 3,
        child: active
            ? ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: const LinearProgressIndicator(
                  minHeight: 3,
                  backgroundColor: Color(0xffdcefe3),
                  valueColor: AlwaysStoppedAnimation<Color>(_brand),
                ),
              )
            : null,
      );
}
