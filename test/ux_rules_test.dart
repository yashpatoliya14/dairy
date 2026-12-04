import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source checks for touch and accessibility rules, so new screens keep them.

/// Every `opener(...)` call in [source], as text.
Iterable<(int line, String text)> _calls(String source, String opener) sync* {
  for (final m in RegExp('(?<![A-Za-z_.])${RegExp.escape(opener)}').allMatches(source)) {
    var i = m.end, depth = 1;
    String? quote;
    while (depth > 0 && i < source.length) {
      final c = source[i];
      if (quote != null) {
        if (c == '\\') {
          i += 2;
          continue;
        }
        if (c == quote) quote = null;
      } else if (c == "'" || c == '"') {
        quote = c;
      } else if ('([{'.contains(c)) {
        depth++;
      } else if (')]}'.contains(c)) {
        depth--;
      }
      i++;
    }
    yield ('\n'.allMatches(source.substring(0, m.start)).length + 1, source.substring(m.start, i));
  }
}

List<File> get _dartFiles => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .toList();

void main() {
  test('every IconButton has a tooltip (screen readers and long-press hint)', () {
    final missing = [
      for (final f in _dartFiles)
        for (final (line, call) in _calls(f.readAsStringSync(), 'IconButton('))
          if (!call.contains('tooltip:')) '${f.path}:$line',
    ];
    expect(missing, isEmpty);
  });

  test('every single-line text field sets its keyboard action (next / done / search)', () {
    final missing = <String>[];
    for (final f in _dartFiles) {
      final src = f.readAsStringSync();
      for (final opener in ['TextField(', 'TextFormField(']) {
        for (final (line, call) in _calls(src, opener)) {
          final multiLine = RegExp(r'maxLines:\s*(null|[2-9])').hasMatch(call);
          if (!multiLine && !call.contains('textInputAction')) missing.add('${f.path}:$line');
        }
      }
    }
    expect(missing, isEmpty);
  });

  test('dialogs use the shared AppDialog (no new AlertDialog)', () {
    final alerts = [
      for (final f in _dartFiles)
        if (!f.path.contains('lib/ui/'))
          for (final (line, _) in _calls(f.readAsStringSync(), 'AlertDialog(')) '${f.path}:$line',
    ];
    expect(alerts, isEmpty);
  });
}
