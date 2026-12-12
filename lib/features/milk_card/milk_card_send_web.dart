import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:dairy/ui/ui.dart';
import 'package:dairy/core/l10n/app_language.dart';

@JS('File')
extension type _JsFile._(JSObject _) implements JSObject {
  external factory _JsFile(JSArray<JSAny> parts, String name, JSObject options);
}

@JS('navigator')
external JSObject get _navigator;

@JS('URL.createObjectURL')
external String _createObjectUrl(JSObject blob);

@JS('URL.revokeObjectURL')
external void _revokeObjectUrl(String url);

@JS('document.createElement')
external JSObject _createElement(String tag);

/// Web: share sheet with the PDF (iPhone Safari, Android Chrome); browsers that can't
/// share files get a download instead. The phone number can't preselect a chat here.
Future<void> sendPdfFile(Uint8List pdf, String fileName, {required String phone, String? text}) async {
  final file = _JsFile([pdf.toJS].toJS, fileName, JSObject()..['type'] = 'application/pdf'.toJS);
  final data = JSObject()..['files'] = [file].toJS;
  if (text != null) data['title'] = text.toJS;

  final canShare = _navigator.has('canShare') &&
      _navigator.callMethod<JSBoolean>('canShare'.toJS, data).toDart;
  if (!canShare) return _download(file, fileName);

  try {
    await _share(data);
  } catch (e) {
    if ('$e'.contains('AbortError')) return; // user closed the share sheet
    if (!'$e'.contains('NotAllowedError')) rethrow;
    // Building the PDF outlasted the tap that started it (Safari), so ask for one more tap.
    final context = navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    await showDialog<void>(context: context, builder: (_) => AppDialog(
      icon: Icons.picture_as_pdf_outlined,
      title: T.t('PDF ready'),
      actions: [
        AppButton.outline(label: T.t('Cancel'), size: AppButtonSize.medium, onPressed: () => closePage()),
        AppButton(
          label: T.t('Send PDF'),
          size: AppButtonSize.medium,
          onPressed: () {
            closePage();
            _share(data).then((_) {}, onError: (_) {}); // runs inside this tap; a cancel is fine
          },
        ),
      ],
    ));
  }
}

Future<void> _share(JSObject data) =>
    _navigator.callMethod<JSPromise>('share'.toJS, data).toDart;

void _download(JSObject file, String fileName) {
  final url = _createObjectUrl(file);
  _createElement('a')
    ..['href'] = url.toJS
    ..['download'] = fileName.toJS
    ..callMethod<JSAny?>('click'.toJS);
  Future.delayed(const Duration(minutes: 1), () => _revokeObjectUrl(url));
}
