import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;

/// Text this long (the customer list, a day's summary, a saved copy of them) is parsed on a
/// background isolate, so the screen keeps drawing meanwhile. Shorter text is parsed right away:
/// starting an isolate would cost more than it saves. On web, compute parses in place.
const backgroundJsonChars = 48 * 1024;

Future<dynamic> decodeJson(String source) async =>
    source.length < backgroundJsonChars ? jsonDecode(source) : compute(_decode, source, debugLabel: 'decodeJson');

dynamic _decode(String source) => jsonDecode(source);
