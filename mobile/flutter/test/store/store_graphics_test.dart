import 'dart:convert';
import 'dart:io';
import 'dart:math';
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
// The generator's own limits for Figma's and Chromium's antialiasing.
const _figmaMaxMeanDiff = 1.0;
const _figmaMaxBoxDriftPx = 2;
const _figmaMaxInkRatioDiff = 0.1;
const _figmaTilePx = 32;
const _figmaMaxTileMeanDiff = 12.0;
const _ground = [0xEE, 0xF1, 0xF6];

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

/// OS/2 sxHeight over unitsPerEm of a TrueType file.
double _xHeightRatio(String path) {
  final b = ByteData.sublistView(File(path).readAsBytesSync());
  final tables = <String, int>{};
  for (var i = 0; i < b.getUint16(4); i++) {
    final at = 12 + 16 * i;
    tables[String.fromCharCodes([
      for (var k = 0; k < 4; k++) b.getUint8(at + k),
    ])] = b.getUint32(
      at + 8,
    );
  }
  final os2 = tables['OS/2'];
  final head = tables['head'];
  expect(os2, isNotNull, reason: '$path has no OS/2 table');
  expect(head, isNotNull, reason: '$path has no head table');
  expect(b.getUint16(os2!), greaterThanOrEqualTo(2), reason: 'no sxHeight');
  return b.getInt16(os2 + 86) / b.getUint16(head! + 18);
}

/// The font size the Logo's letters read as at [height]: the Letters layer
/// is one outlined vector (the SVG's last path), so its x-height (baseline of
/// the ascender glyph to the flat top of the shortest outer glyph) over the
/// font's x-height ratio is its em, scaled from the view box to [height].
double _wordmarkLetterPx(String svgPath, String fontPath, num height) {
  final svg = File(svgPath).readAsStringSync();
  final viewBox = RegExp(
    'viewBox="([^"]+)"',
  ).firstMatch(svg)!.group(1)!.split(RegExp(r'\s+')).map(double.parse).toList();
  final d = RegExp('<path d="([^"]+)"').allMatches(svg).last.group(1)!;
  expect(
    RegExp(r'[^MLQZ0-9.\s-]').hasMatch(d),
    isFalse,
    reason: '$svgPath letters use commands other than M L Q Z',
  );
  final boxes = [
    for (final part in d.split('M').where((p) => p.trim().isNotEmpty))
      () {
        final n = RegExp(
          r'-?\d+(?:\.\d+)?',
        ).allMatches(part).map((m) => double.parse(m.group(0)!)).toList();
        final xs = [for (var i = 0; i < n.length; i += 2) n[i]];
        final ys = [for (var i = 1; i < n.length; i += 2) n[i]];
        return (
          x0: xs.reduce(min),
          x1: xs.reduce(max),
          y0: ys.reduce(min),
          y1: ys.reduce(max),
        );
      }(),
  ];
  // Counters (the holes of p, a, e) sit inside another glyph's box.
  final outer = [
    for (final b in boxes)
      if (!boxes.any(
        (o) =>
            !identical(o, b) &&
            o.x0 <= b.x0 &&
            o.x1 >= b.x1 &&
            o.y0 <= b.y0 &&
            o.y1 >= b.y1,
      ))
        b,
  ];
  final ascender = outer.reduce((a, b) => b.y0 < a.y0 ? b : a);
  final xTop = outer
      .where((b) => !identical(b, ascender))
      .map((b) => b.y0)
      .reduce(max);
  final em = (ascender.y1 - xTop) / _xHeightRatio(fontPath);
  return em * height / viewBox[3];
}

typedef _Ink = ({int x0, int y0, int x1, int y1, int count});

/// Where an element's ink lands: its bounds across the rows of [box] (8 px
/// padded, full width) and the ink pixels inside [box], as the generator
/// counts them.
_Ink _ink(ByteData d, Map<String, num> box) {
  bool inked(int x, int y) {
    final i = (y * 1024 + x) * 4;
    return [0, 1, 2].any((k) => (d.getUint8(i + k) - _ground[k]).abs() > 64);
  }

  var x0 = 1 << 30;
  var y0 = 1 << 30;
  var x1 = -1;
  var y1 = -1;
  var count = 0;
  final top = max(0, box['y']!.floor() - 8);
  final bottom = min(500, (box['y']! + box['height']!).ceil() + 8);
  for (var y = top; y < bottom; y++) {
    for (var x = 0; x < 1024; x++) {
      if (inked(x, y)) {
        x0 = min(x0, x);
        y0 = min(y0, y);
        x1 = max(x1, x);
        y1 = max(y1, y);
      }
    }
  }
  for (
    var y = box['y']!.floor();
    y < (box['y']! + box['height']!).ceil();
    y++
  ) {
    for (
      var x = box['x']!.floor();
      x < (box['x']! + box['width']!).ceil();
      x++
    ) {
      if (inked(x, y)) count++;
    }
  }
  return (x0: x0, y0: y0, x1: x1, y1: y1, count: count);
}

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
      final wordmark = spec['wordmark'] as Map;
      final fonts = {
        for (final t in texts.values) 'assets/fonts/${_fontFile(t)}',
        (wordmark['letters'] as Map)['font'] as String,
      }.toList()..sort();
      expect(inputs.keys.toList(), [
        _generator,
        _spec,
        wordmark['file'] as String,
        ...fonts,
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
      final wordmark = spec['wordmark'] as Map;
      final letters = _wordmarkLetterPx(
        wordmark['file'] as String,
        (wordmark['letters'] as Map)['font'] as String,
        (wordmark['box'] as Map)['height'] as num,
      );
      expect(
        letters,
        greaterThanOrEqualTo(_minTypePx),
        reason: 'the wordmark letters read as $letters px',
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
      expect(a.lengthInBytes, 1024 * 500 * 4);
      int diff(int x, int y) {
        final i = (y * 1024 + x) * 4;
        var s = 0;
        for (var k = 0; k < 3; k++) {
          s += (a.getUint8(i + k) - b.getUint8(i + k)).abs();
        }
        return s;
      }

      var sum = 0;
      var worstTile = 0.0;
      var tiles = 0;
      for (var ty = 0; ty < 500; ty += _figmaTilePx) {
        for (var tx = 0; tx < 1024; tx += _figmaTilePx) {
          var tileSum = 0;
          var n = 0;
          for (var y = ty; y < min(ty + _figmaTilePx, 500); y++) {
            for (var x = tx; x < min(tx + _figmaTilePx, 1024); x++) {
              tileSum += diff(x, y);
              n += 3;
            }
          }
          sum += tileSum;
          worstTile = max(worstTile, tileSum / n);
          tiles++;
        }
      }
      expect(tiles, 32 * 16);
      expect(sum / (1024 * 500 * 3), lessThanOrEqualTo(_figmaMaxMeanDiff));
      expect(
        worstTile,
        lessThanOrEqualTo(_figmaMaxTileMeanDiff),
        reason: 'a $_figmaTilePx px tile differs from the Figma render',
      );

      // Each element's ink lands where the render has it, in the same amount.
      final boxes = {
        'wordmark': (spec['wordmark'] as Map)['box'] as Map,
        for (final MapEntry(key: id, value: t) in texts.entries)
          id: t['box'] as Map,
      };
      expect(boxes.keys, containsAll(['wordmark', 'eyebrow', 'headline']));
      for (final MapEntry(key: id, value: box) in boxes.entries) {
        final mine = _ink(a, box.cast<String, num>());
        final figma = _ink(b, box.cast<String, num>());
        expect(figma.count, greaterThan(1000), reason: 'render has no $id');
        expect(mine.count, greaterThan(0), reason: 'the picture has no $id');
        final drift = [
          mine.x0 - figma.x0,
          mine.y0 - figma.y0,
          mine.x1 - figma.x1,
          mine.y1 - figma.y1,
        ].map((v) => v.abs()).reduce(max);
        expect(
          drift,
          lessThanOrEqualTo(_figmaMaxBoxDriftPx),
          reason: '$id ink moved $drift px from the Figma render',
        );
        expect(
          (mine.count - figma.count).abs() / figma.count,
          lessThanOrEqualTo(_figmaMaxInkRatioDiff),
          reason: '$id ink ${mine.count} px against ${figma.count} in Figma',
        );
      }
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

  test('the iOS icon bundle is what build_icon_bundle drew from mark.svg', () {
    final manifest = _json('assets/brand/icon-bundle.manifest.json');
    final inputs = (manifest['inputs'] as Map).cast<String, String>();
    final outputs = (manifest['outputs'] as Map).cast<String, String>();
    expect(inputs.keys.toList(), [
      'tool/build_icon_bundle.mjs',
      'assets/brand/src/mark.svg',
    ]);
    // Every file Xcode reads from the bundle is one the run wrote.
    final bundle = Directory('ios/Runner/AppIcon.icon');
    final files = [
      for (final f in bundle.listSync(recursive: true))
        if (f is File && !f.uri.pathSegments.last.startsWith('.')) f.path,
    ]..sort();
    expect(files, isNotEmpty);
    expect(outputs.keys.toList()..sort(), files);
    for (final MapEntry(key: file, value: hash) in {
      ...inputs,
      ...outputs,
    }.entries) {
      expect(
        _sha(file),
        hash,
        reason: '$file changed: rerun node tool/build_icon_bundle.mjs',
      );
    }
    // The glass layers draw the mark's own ring and letter paths.
    final mark = [
      for (final m in RegExp(
        '<path d="([^"]+)"',
      ).allMatches(File('assets/brand/src/mark.svg').readAsStringSync()))
        m.group(1)!,
    ];
    expect(mark, hasLength(2));
    for (final (i, layer) in ['ring', 'letter'].indexed) {
      expect(
        File('${bundle.path}/Assets/$layer.svg').readAsStringSync(),
        contains('d="${mark[i]}"'),
        reason: '$layer.svg is not the mark.svg $layer',
      );
    }
  });

  test('the README and make brand-assets name every source the run draws', () {
    final sources = {
      for (final m in [
        'assets/brand/brand-assets.manifest.json',
        'assets/brand/icon-bundle.manifest.json',
      ])
        for (final file in (_json(m)['inputs'] as Map).keys.cast<String>())
          if (file.endsWith('.svg')) file,
    };
    expect(sources, contains('assets/brand/src/mark-dark.svg'));
    final readme = File('store/README.md').readAsStringSync();
    final run = readme.indexOf('`make brand-assets`');
    expect(run, greaterThan(0));
    final help = File(
      '../../Makefile',
    ).readAsLinesSync().singleWhere((l) => l.startsWith('brand-assets:'));
    for (final file in sources) {
      expect(
        readme.substring(0, run),
        contains('`$file`'),
        reason: 'store/README.md must name $file before make brand-assets',
      );
      expect(
        help,
        contains(file),
        reason: 'the make brand-assets help must name $file',
      );
    }
  });
}
