import 'package:dairy/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  testWidgets('AppButton: taps when enabled; disabled and loading ignore taps and keep their size', (tester) async {
    var taps = 0;
    Future<void> show({VoidCallback? onPressed, bool loading = false}) =>
        tester.pumpWidget(_host(SizedBox(width: 300, child: AppButton(label: 'Save', onPressed: onPressed, loading: loading))));

    await show(onPressed: () => taps++);
    final enabledSize = tester.getSize(find.byType(AppButton));
    await tester.tap(find.text('Save'));
    expect(taps, 1);
    expect(enabledSize.height, AppButtonSize.large.height);

    await show(onPressed: null);
    await tester.tap(find.text('Save'), warnIfMissed: false);
    expect(taps, 1);

    await show(onPressed: () => taps++, loading: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Save'), warnIfMissed: false);
    expect(taps, 1);
    expect(tester.getSize(find.byType(AppButton)), enabledSize); // no layout jump while loading
  });

  testWidgets('AppButton: sizes and expand', (tester) async {
    await tester.pumpWidget(_host(const Column(mainAxisSize: MainAxisSize.min, children: [
      AppButton(label: 'Wide', onPressed: null, size: AppButtonSize.small),
      AppButton.text(label: 'Tight', onPressed: null),
    ])));
    expect(tester.getSize(find.widgetWithText(AppButton, 'Wide')).height, AppButtonSize.small.height);
    expect(tester.getSize(find.widgetWithText(AppButton, 'Wide')).width, greaterThan(
        tester.getSize(find.widgetWithText(AppButton, 'Tight')).width));
  });

  testWidgets('showAppConfirm returns true on confirm and false on cancel or outside tap', (tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showAppConfirm(context,
              title: 'Delete item?', message: 'Ghee • ₹50', confirmLabel: 'Delete', cancelLabel: 'Cancel', danger: true),
          child: const Text('open'),
        ),
      ),
    ));
    Future<void> open() async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('Delete item?'), findsOneWidget);
    expect(find.text('Ghee • ₹50'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(result, isTrue);

    await open();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);

    await open();
    await tester.tapAt(const Offset(5, 5)); // outside the dialog
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  testWidgets('AppCard taps and AppSectionCard shows its title', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_host(Column(mainAxisSize: MainAxisSize.min, children: [
      AppCard(onTap: () => taps++, child: const Text('card')),
      const AppSectionCard(title: 'Contact', icon: Icons.badge_outlined, child: Text('body')),
    ])));
    await tester.tap(find.text('card'));
    expect(taps, 1);
    expect(find.text('Contact'), findsOneWidget);
  });

  testWidgets('AppHeaderTitle shows the icon badge and title without overflow on a small phone', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: const AppHeaderTitle(icon: Icons.people, title: 'A very long dairy name that does not fit at all'),
          actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.refresh))],
        ),
      ),
    ));
    expect(find.byIcon(Icons.people), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
