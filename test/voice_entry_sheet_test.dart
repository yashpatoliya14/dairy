import 'dart:convert';

import 'package:dairy/features/voice_entry/voice_entry_sheet.dart';
import 'package:dairy/ui/app_nav.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:speech_to_text_platform_interface/speech_to_text_platform_interface.dart';

import 'test_scope.dart';
import 'test_theme.dart';

/// The phone's recognizer: counts listen calls (each one beeps on many phones) and lets the test
/// send results and statuses.
class _FakeSpeech extends SpeechToTextPlatform {
  int listens = 0;

  @override
  Future<bool> initialize({debugLogging = false, List<SpeechConfigOption>? options}) async => true;

  @override
  Future<bool> listen({
    String? localeId,
    partialResults = true,
    onDevice = false,
    int listenMode = 0,
    sampleRate = 0,
    SpeechListenOptions? options,
  }) async {
    listens++;
    onStatus?.call('listening');
    return true;
  }

  @override
  Future<void> stop() async => onStatus?.call('done');

  @override
  Future<void> cancel() async {}

  void say(String words, {bool isFinal = true}) => onTextRecognition?.call(jsonEncode({
        'alternates': [
          {'recognizedWords': words, 'confidence': 0.9},
        ],
        'resultType': isFinal ? 2 : 0,
      }));
}

/// The mic pulses while listening, so pumpAndSettle would never finish: pump a fixed time.
Future<void> pumpFor(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // One recognizer for the whole file: the sheet sets it up once per app run, like the real one.
  final speech = _FakeSpeech();
  setUpAll(() => SpeechToTextPlatform.instance = speech);
  setUp(() => speech.listens = 0);

  Future<void> openSheet(WidgetTester tester) async {
    await tester.pumpWidget(withProviders(MaterialApp(
      navigatorKey: navigatorKey,
      theme: testAppTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => showVoiceEntrySheet(context), child: const Text('open')),
        ),
      ),
    )));
    await tester.tap(find.text('open'));
    await pumpFor(tester);
  }

  testWidgets('listens once when opened; silence does not restart the mic (no beeps), a tap does', (tester) async {
    await openSheet(tester);
    expect(speech.listens, 1);
    expect(find.text('Listening...'), findsOneWidget);

    speech.onStatus?.call('doneNoResult'); // the phone stopped: nothing was said
    await tester.pump(const Duration(seconds: 10));
    await pumpFor(tester);
    expect(speech.listens, 1);
    expect(find.text('Did not hear anything. Tap the mic and speak again.'), findsOneWidget);

    await tester.tap(find.text('Speak again'));
    await pumpFor(tester);
    expect(speech.listens, 2);
    expect(find.text('Listening...'), findsOneWidget);
  });

  testWidgets('a name with no matching customer says so and waits for a tap', (tester) async {
    await openSheet(tester);
    speech.say('Ramesh');
    await pumpFor(tester);
    expect(speech.listens, 1);
    expect(find.textContaining('Ramesh'), findsOneWidget); // the note, not a stale transcript
    expect(find.text('Tap to speak'), findsOneWidget);
  });

  testWidgets('tapping the mic while listening stops it and uses the words heard so far', (tester) async {
    await openSheet(tester);
    speech.say('Suresh', isFinal: false);
    await tester.pump();
    expect(find.text('Suresh'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Tap to stop'));
    await pumpFor(tester);
    expect(speech.listens, 1);
    expect(find.text('Tap to speak'), findsOneWidget); // no customers: back to waiting
  });
}
