import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:apparule/src/core/utils/jpeg_encoder.dart';
import 'package:flutter_test/flutter_test.dart';

/// Straight RGBA of a [width] x [height] picture: red rising to the right,
/// green rising downwards, blue constant.
Uint8List _gradient(int width, int height, {int alpha = 255}) {
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final at = (y * width + x) * 4;
      pixels[at] = x * 255 ~/ (width - 1);
      pixels[at + 1] = y * 255 ~/ (height - 1);
      pixels[at + 2] = 90;
      pixels[at + 3] = alpha;
    }
  }
  return pixels;
}

Future<({int width, int height, Uint8List rgba})> _decode(
  Uint8List jpeg,
) async {
  final codec = await ui.instantiateImageCodec(jpeg);
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final data = await image.toByteData();
  final decoded = (
    width: image.width,
    height: image.height,
    rgba: data!.buffer.asUint8List(),
  );
  image.dispose();
  codec.dispose();
  return decoded;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('writes a JFIF file that opens at the size it was given, edges '
      'that are not multiples of 8 included', () async {
    final jpeg = encodeJpeg(_gradient(37, 21), width: 37, height: 21);

    expect(jpeg.sublist(0, 2), <int>[0xFF, 0xD8]);
    expect(jpeg.sublist(jpeg.length - 2), <int>[0xFF, 0xD9]);
    final decoded = await _decode(jpeg);
    expect(decoded.width, 37);
    expect(decoded.height, 21);
  });

  test('the picture that comes back is the picture that went in', () async {
    const side = 64;
    final source = _gradient(side, side);
    final decoded = await _decode(
      encodeJpeg(source, width: side, height: side),
    );

    var worst = 0;
    var total = 0;
    for (var i = 0; i < source.length; i++) {
      if (i % 4 == 3) continue;
      final off = (source[i] - decoded.rgba[i]).abs();
      total += off;
      if (off > worst) worst = off;
    }
    expect(total / (side * side * 3), lessThan(3));
    expect(worst, lessThan(24));
  });

  test('a see-through picture is written over white, not black', () async {
    const side = 16;
    final clear = Uint8List(side * side * 4);
    final decoded = await _decode(encodeJpeg(clear, width: side, height: side));

    for (var i = 0; i < clear.length; i += 4) {
      expect(decoded.rgba[i], greaterThan(245));
      expect(decoded.rgba[i + 1], greaterThan(245));
      expect(decoded.rgba[i + 2], greaterThan(245));
    }
  });

  test('a lower quality writes fewer bytes', () {
    final pixels = _gradient(96, 96);
    final fine = encodeJpeg(pixels, width: 96, height: 96, quality: 95);
    final coarse = encodeJpeg(pixels, width: 96, height: 96, quality: 30);

    expect(coarse.length, lessThan(fine.length));
  });
}
