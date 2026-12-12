import 'package:dairy/core/services/resume_refresh.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Screen extends StatefulWidget {
  const _Screen(this.calls);
  final List<String> calls;
  @override
  State<_Screen> createState() => _ScreenState();
}

class _ScreenState extends State<_Screen> with ResumeRefreshMixin {
  @override
  void onAppResumed() => widget.calls.add('reload');
  @override
  Widget build(BuildContext context) => const Text('bill');
}

void main() {
  tearDown(() => ResumeRefresh.paymentInProgress = false);

  testWidgets('the open screen reloads once after 30s+ away, not after a quick look elsewhere', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(home: _Screen(calls)));

    ResumeRefresh.appResumed(const Duration(seconds: 5));
    expect(calls, isEmpty);
    ResumeRefresh.appResumed(const Duration(minutes: 2));
    expect(calls, ['reload']);
  });

  testWidgets('no reload while a payment is open (Razorpay backgrounds the app)', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(home: _Screen(calls)));
    ResumeRefresh.paymentInProgress = true;
    ResumeRefresh.appResumed(const Duration(minutes: 5));
    expect(calls, isEmpty);
  });

  testWidgets('a screen covered by another one does not reload; the one on top does', (tester) async {
    final under = <String>[], top = <String>[];
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: _Screen(under)));
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => _Screen(top)));
    await tester.pumpAndSettle();
    ResumeRefresh.appResumed(const Duration(minutes: 1));
    expect(top, ['reload']);
    expect(under, isEmpty);
  });

  testWidgets('a closed screen stops listening', (tester) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(home: _Screen(calls)));
    await tester.pumpWidget(const MaterialApp(home: Text('other')));
    ResumeRefresh.appResumed(const Duration(minutes: 1));
    expect(calls, isEmpty);
  });
}
