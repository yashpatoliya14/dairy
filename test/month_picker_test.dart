import 'package:dairy/widgets/app_date_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('month picker shows 12 months and returns the tapped one', (tester) async {
    DateTime? picked;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => picked = await showAppMonthPicker(
            context: context,
            initialDate: DateTime(2026, 12),
            firstDate: DateTime(2020),
            lastDate: DateTime(2027, 12),
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('January'), findsOneWidget);
    expect(find.text('December'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    expect(find.text('2025'), findsOneWidget);
    await tester.tap(find.text('March'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2025, 3));
  });
}
