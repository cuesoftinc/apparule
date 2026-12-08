import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

// The store listing graphics (store/README.md) meet each store's file rules,
// stay exports of the approved app icon, and the feature graphic is the
// Figma frame drawn with the landing HERO words (tool/gen_store_graphics.mjs).

const _appStoreIcon = 'store/app-store/app-store-icon-1024.png';
const _playIcon = 'store/google-play/play-icon-512.png';
const _feature = 'store/google-play/feature-graphic-1024x500.png';
const _source = 'assets/brand/icon_ios.png';
const _spec = 'store/source/feature-graphic.figma.json';
const _figmaRender = 'store/source/feature-graphic.figma.png';
const _manifest = 'store/source/feature-graphic.manifest.json';
const _landing = '../../web/src/components/landing/landing-content.ts';
const _generator = 'tool/gen_store_graphics.mjs';

// Play shows the 1024 px graphic about 360 dp wide on a phone.
const _minTypePx = 40;
// The generator's own limit for Figma's and Chromium's antialiasing.
const _figmaMaxMeanDiff = 2.5;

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

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

/// HERO.eyebrow and HERO.headline as the landing ships them.
Map<String, String> _hero() {
  final src = File(_landing).readAsStringSync();
  final hero = RegExp(
    r'export const HERO = \{([\s\S]*?)\} as const;',
  ).firstMatch(src)?.group(1);
  expect(hero, isNotNull, reason: '$_landing has no HERO');
  String field(String name) {
    final v = RegExp('$name: "([^"]+)"').firstMatch(hero!)?.group(1);
    expect(v, isNotNull, reason: 'HERO.$name not found');
    return v!;
  }

  return {'eyebrow': field('eyebrow'), 'headline': field('headline')};
}

String _sha(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

String _fontFile(Map<String, dynamic> t) =>
    '${(t['fontFamily'] as String).replaceAll(' ', '')}-${t['fontStyle']}.ttf';

List<int> _hex(String hex) => [
  for (var i = 1; i < 7; i += 2) int.parse(hex.substring(i, i + 2), radix: 16),
];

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

  group('Play feature graphic is the Figma frame with the HERO words', () {
    final spec = _json(_spec);
    final manifest = _json(_manifest);
    final texts = (spec['texts'] as Map).cast<String, Map<String, dynamic>>();

    test('the frame and the drawn words equal the landing HERO', () {
      final hero = _hero();
      for (final id in ['eyebrow', 'headline']) {
        expect(
          texts[id]!['characters'],
          hero[id],
          reason: 'Figma frame ${spec['nodeId']} $id differs from HERO.$id',
        );
        expect(
          (manifest['words'] as Map)[id],
          hero[id],
          reason: 'HERO.$id changed: rerun node $_generator',
        );
      }
    });

    test('the committed picture is the one the generator wrote', () {
      expect(
        _sha(_feature),
        manifest['image'],
        reason: '$_feature was not written by $_generator',
      );
    });

    test('no input changed since the picture was drawn', () {
      final inputs = (manifest['inputs'] as Map).cast<String, String>();
      final wordmark = (spec['wordmark'] as Map)['file'] as String;
      final fonts = {for (final t in texts.values) _fontFile(t)}.toList()
        ..sort();
      expect(inputs.keys.toList(), [
        _generator,
        _spec,
        wordmark,
        for (final f in fonts) 'assets/fonts/$f',
      ]);
      for (final MapEntry(key: file, value: hash) in inputs.entries) {
        expect(_sha(file), hash, reason: '$file changed: rerun $_generator');
      }
      expect((manifest['figma'] as Map)['nodeId'], spec['nodeId']);
    });

    test('no type under $_minTypePx px on the 1024 px canvas', () {
      expect(texts, isNotEmpty);
      for (final MapEntry(key: id, value: t) in texts.entries) {
        expect(
          t['fontSize'] as num,
          greaterThanOrEqualTo(_minTypePx),
          reason: '$id is ${t['fontSize']} px, unreadable at phone width',
        );
      }
      // The Logo wordmark sets its letters at 22 px in a 28 px tall box (the
      // Wordmark text style), so its letters are 40 px from 51 px tall.
      final wordmark = ((spec['wordmark'] as Map)['box'] as Map)['height'];
      expect(
        (wordmark as num) * 22 / 28,
        greaterThanOrEqualTo(_minTypePx),
        reason: 'the wordmark letters are under $_minTypePx px',
      );
    });

    test('each line is drawn in its colour inside its Figma box', () async {
      final png = await _rgba(_feature);
      expect([spec['width'], spec['height']], [1024, 500]);
      for (final MapEntry(key: id, value: t) in texts.entries) {
        final ink = _hex((t['fill'] as Map)['hex'] as String);
        final box = (t['box'] as Map).cast<String, num>();
        var hits = 0;
        for (var y = box['y']!.floor(); y < (box['y']! + box['height']!); y++) {
          for (
            var x = box['x']!.floor();
            x < (box['x']! + box['width']!);
            x++
          ) {
            final px = _pixel(png, 1024, x, y);
            if ([0, 1, 2].every((k) => (px[k] - ink[k]).abs() <= 6)) hits++;
          }
        }
        // A 40 px line of text lays down thousands of solid pixels.
        expect(hits, greaterThan(2000), reason: '$id ink in its box: $hits px');
      }
    });

    test('the picture matches the Figma frame render', () async {
      final a = await _rgba(_feature);
      final b = await _rgba(_figmaRender);
      expect(b.lengthInBytes, a.lengthInBytes);
      var sum = 0;
      var n = 0;
      for (var i = 0; i < a.lengthInBytes; i += 4) {
        for (var k = 0; k < 3; k++) {
          sum += (a.getUint8(i + k) - b.getUint8(i + k)).abs();
          n++;
        }
      }
      expect(sum / n, lessThanOrEqualTo(_figmaMaxMeanDiff));
    });
  });

  test('the brand PNGs are what gen_brand_assets drew from its sources', () {
    final manifest = _json('assets/brand/brand-assets.manifest.json');
    final inputs = (manifest['inputs'] as Map).cast<String, String>();
    final outputs = (manifest['outputs'] as Map).cast<String, String>();
    expect(inputs.keys, contains('tool/gen_brand_assets.mjs'));
    expect(outputs.keys, contains(_source));
    // Every brand PNG the icon and splash tools read is one the run wrote.
    final used = {
      for (final config in ['pubspec.yaml', 'flutter_native_splash.yaml'])
        for (final m in RegExp(
          r'assets/brand/\w+\.png',
        ).allMatches(File(config).readAsStringSync()))
          m.group(0)!,
    };
    expect(used, isNotEmpty);
    expect(outputs.keys, containsAll(used));
    for (final MapEntry(key: file, value: hash) in {
      ...inputs,
      ...outputs,
    }.entries) {
      expect(
        _sha(file),
        hash,
        reason: '$file changed: rerun node tool/gen_brand_assets.mjs',
      );
    }
  });
}
