import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

// The store listing graphics (store/README.md) meet each store's file rules
// and stay exports of the approved app icon (tool/gen_store_graphics.mjs).

const _appStoreIcon = 'store/app-store/app-store-icon-1024.png';
const _playIcon = 'store/google-play/play-icon-512.png';
const _feature = 'store/google-play/feature-graphic-1024x500.png';
const _source = 'assets/brand/icon_ios.png';

const _colourRgb = 2;
const _colourRgba = 6;

class _Png {
  _Png(this.bytes);

  final Uint8List bytes;

  bool get signed =>
      bytes.length > 33 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;

  int _u32(int at) => ByteData.sublistView(bytes, at, at + 4).getUint32(0);

  int get width => _u32(16);
  int get height => _u32(20);
  int get bitDepth => bytes[24];
  int get colourType => bytes[25];
}

_Png _png(String path) => _Png(File(path).readAsBytesSync());

Future<ByteData> _rgba(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData();
  frame.image.dispose();
  codec.dispose();
  return data!;
}

List<int> _pixel(ByteData d, int width, int x, int y) {
  final i = (y * width + x) * 4;
  return [d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2)];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('App Store icon: 1024 x 1024 PNG with no alpha', () {
    final png = _png(_appStoreIcon);
    expect(png.signed, isTrue);
    expect([png.width, png.height], [1024, 1024]);
    expect(png.colourType, _colourRgb, reason: 'App Store refuses alpha');
    expect(png.bitDepth, 8);
  });

  test('Play icon: 512 x 512, 32-bit with alpha, under 1 MB', () {
    final png = _png(_playIcon);
    expect(png.signed, isTrue);
    expect([png.width, png.height], [512, 512]);
    expect(png.colourType, _colourRgba);
    expect(png.bitDepth, 8);
    expect(png.bytes.length, lessThan(1024 * 1024));
  });

  test('Play feature graphic: 1024 x 500, 24-bit with no alpha', () {
    final png = _png(_feature);
    expect(png.signed, isTrue);
    expect([png.width, png.height], [1024, 500]);
    expect(png.colourType, _colourRgb, reason: 'Play refuses alpha here');
    expect(png.bitDepth, 8);
  });

  test('both icons are the approved icon, square and opaque', () async {
    final source = await _rgba(_source);
    final appStore = await _rgba(_appStoreIcon);
    expect(
      appStore.buffer.asUint8List(),
      source.buffer.asUint8List(),
      reason: 'the App Store icon is icon_ios.png, not a redraw',
    );

    final play = await _rgba(_playIcon);
    const violet = [0x6D, 0x5B, 0xE8];
    for (final (x, y) in [(0, 0), (511, 0), (0, 511), (511, 511)]) {
      final px = _pixel(play, 512, x, y);
      for (var k = 0; k < 3; k++) {
        expect(
          (px[k] - violet[k]).abs(),
          lessThanOrEqualTo(2),
          reason: 'Play icon corner $x,$y is the Violet tile, not rounded',
        );
      }
      expect(play.getUint8((y * 512 + x) * 4 + 3), 255);
    }
    // The centre of the Play tile shows what the source's centre shows.
    final c = _pixel(play, 512, 256, 256);
    final s = _pixel(source, 1024, 512, 512);
    for (var k = 0; k < 3; k++) {
      expect((c[k] - s[k]).abs(), lessThanOrEqualTo(8));
    }
  });
}
