import 'package:dairy/widgets/paged_list_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('PagedListView reveals the next page on scroll', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PagedListView<int>(
          header: const [Text('header')],
          items: List.generate(50, (i) => i),
          itemBuilder: (_, i) => SizedBox(height: 60, child: Text('item $i')),
        ),
      ),
    ));

    expect(find.text('header'), findsOneWidget);
    expect(find.text('item 0'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('item 49'), 300);
    expect(find.text('item 49'), findsOneWidget);
    // All pages loaded: no loader row left at the end.
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
