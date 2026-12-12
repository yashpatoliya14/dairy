import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:dairy/core/l10n/app_language.dart';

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

const _monthNames = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Month picker: year arrows over a 12-month grid. Tapping a month returns its 1st day.
Future<DateTime?> showAppMonthPicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
}) {
  var year = initialDate.year;
  return showDialog<DateTime>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              color: _brandDark,
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
              child: Row(
                children: [
                  IconButton(
                    tooltip: T.t('Previous year'),
                    color: Colors.white,
                    onPressed: year > firstDate.year ? () => setState(() => year--) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(T.t('Select month'),
                            style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                        Text('$year',
                            style: GoogleFonts.spaceGrotesk(
                                color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: T.t('Next year'),
                    color: Colors.white,
                    onPressed: year < lastDate.year ? () => setState(() => year++) : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: GridView.count(
                crossAxisCount: 3,
                shrinkWrap: true,
                childAspectRatio: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var m = 1; m <= 12; m++)
                    Builder(builder: (context) {
                      final date = DateTime(year, m);
                      final enabled = !date.isBefore(DateTime(firstDate.year, firstDate.month)) &&
                          !date.isAfter(DateTime(lastDate.year, lastDate.month));
                      final selected = year == initialDate.year && m == initialDate.month;
                      return Material(
                        color: selected ? _brand : const Color(0xfff1f5f9),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: enabled ? () => Navigator.pop(context, date) : null,
                          child: Center(
                            child: Text(
                              T.t(_monthNames[m - 1]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                                color: selected
                                    ? Colors.white
                                    : enabled
                                        ? const Color(0xff1f2937)
                                        : Colors.grey.shade400,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 12, 12),
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.grey.shade700),
                  onPressed: () => Navigator.pop(context),
                  child: Text(T.t('Cancel'), style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ),
            ),
          ],
        ),
          ),
        ),
      ),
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
