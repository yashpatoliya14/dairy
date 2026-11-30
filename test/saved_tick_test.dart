import 'package:dairy/widgets/saved_tick.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('saved tick vibrates, shows, and removes itself', (tester) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add('${call.arguments}');
      return null;
    });
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) => TextButton(onPressed: () => showSavedTick(context), child: const Text('save'))),
    ));

    await tester.tap(find.text('save'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(haptics, ['HapticFeedbackType.mediumImpact']);

    await tester.pump(const Duration(seconds: 1));
    expect(find.byIcon(Icons.check_rounded), findsNothing);
  });

  testWidgets('not-saved buzz pulses twice', (tester) async {
    final haptics = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add('${call.arguments}');
      return null;
    });
    notSavedBuzz();
    await tester.pump(const Duration(milliseconds: 200));
    expect(haptics, ['HapticFeedbackType.heavyImpact', 'HapticFeedbackType.heavyImpact']);
  });
}
