import 'dart:typed_data';

import 'package:dairy/features/milk_card/milk_card_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

/// Light-blue card with a name line, a 200px checkerboard "QR" and a UPI text line.
Uint8List gpayCard(int w, int h) {
  final px = Uint8List(w * h * 4);
  void fill(int x0, int y0, int x1, int y1, int v) {
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * w + x) * 4;
        px[i] = px[i + 1] = v;
        px[i + 2] = v == 0 ? 0 : 251;
        px[i + 3] = 255;
      }
    }
  }

  fill(0, 0, w, h, 238); // background
  fill(120, 40, 280, 52, 0); // name text
  for (var y = 0; y < 20; y++) {
    for (var x = 0; x < 20; x++) {
      if ((x + y).isEven || x < 3 || y < 3 || x > 16 || y > 16) {
        fill(100 + x * 10, 100 + y * 10, 110 + x * 10, 110 + y * 10, 0);
      }
    }
  }
  fill(110, 330, 290, 340, 0); // UPI ID text
  return px;
}

void main() {
  test('crops a GPay-style QR card to the code itself', () {
    final b = qrCodeBounds(gpayCard(400, 420), 400, 420)!;
    expect(b.left, inInclusiveRange(88, 100));
    expect(b.top, inInclusiveRange(88, 100));
    expect(b.width, inInclusiveRange(200, 220));
    expect(b.height, inInclusiveRange(200, 220));
  });

  test('leaves images without a square code alone', () {
    final w = 300, h = 100;
    final px = Uint8List(w * h * 4)..fillRange(0, w * h * 4, 255);
    expect(qrCodeBounds(px, w, h), isNull);
  });
}
