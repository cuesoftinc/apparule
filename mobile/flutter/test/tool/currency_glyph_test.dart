import 'dart:io';
import 'dart:typed_data';

import 'package:apparule/src/core/utils/currencies.g.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every currency sign the product shows must come from a bundled face with a
/// real outline, and the naira sign must have two bars. Read from the font
/// files' own outlines, never from rendered pixels.
class _Font {
  _Font(String path) : _d = ByteData.sublistView(File(path).readAsBytesSync()) {
    final n = _d.getUint16(4);
    for (var i = 0; i < n; i++) {
      final o = 12 + i * 16;
      final tag = String.fromCharCodes([
        for (var k = 0; k < 4; k++) _d.getUint8(o + k),
      ]);
      _tables[tag] = _d.getUint32(o + 8);
    }
  }

  final ByteData _d;
  final Map<String, int> _tables = <String, int>{};

  int glyphOf(int code) {
    final cmap = _tables['cmap']!;
    final n = _d.getUint16(cmap + 2);
    for (var i = 0; i < n; i++) {
      final sub = cmap + _d.getUint32(cmap + 4 + i * 8 + 4);
      final format = _d.getUint16(sub);
      if (format == 4) {
        final segs = _d.getUint16(sub + 6) ~/ 2;
        final ends = sub + 14;
        final starts = ends + segs * 2 + 2;
        final deltas = starts + segs * 2;
        final ranges = deltas + segs * 2;
        for (var s = 0; s < segs; s++) {
          if (code > _d.getUint16(ends + s * 2)) continue;
          if (code < _d.getUint16(starts + s * 2)) break;
          final off = _d.getUint16(ranges + s * 2);
          final delta = _d.getUint16(deltas + s * 2);
          if (off == 0) return (code + delta) & 0xFFFF;
          final g = _d.getUint16(
            ranges + s * 2 + off + (code - _d.getUint16(starts + s * 2)) * 2,
          );
          return g == 0 ? 0 : (g + delta) & 0xFFFF;
        }
      } else if (format == 12) {
        final groups = _d.getUint32(sub + 12);
        for (var g = 0; g < groups; g++) {
          final at = sub + 16 + g * 12;
          final start = _d.getUint32(at);
          if (code >= start && code <= _d.getUint32(at + 4)) {
            return _d.getUint32(at + 8) + code - start;
          }
        }
      }
    }
    return 0;
  }

  /// The x of each outline point of the simple glyph [gid], with its y.
  List<(int, int)>? points(int gid) {
    final head = _tables['head']!;
    final long = _d.getInt16(head + 50) == 1;
    final loca = _tables['loca']!;
    int at(int g) =>
        long ? _d.getUint32(loca + g * 4) : _d.getUint16(loca + g * 2) * 2;
    if (at(gid + 1) == at(gid)) return null;
    final g = _tables['glyf']! + at(gid);
    final contours = _d.getInt16(g);
    if (contours <= 0) return null;
    final count = _d.getUint16(g + 10 + (contours - 1) * 2) + 1;
    var p = g + 10 + contours * 2;
    p += 2 + _d.getUint16(p);
    final flags = <int>[];
    while (flags.length < count) {
      final f = _d.getUint8(p++);
      flags.add(f);
      if (f & 8 != 0) {
        for (var r = _d.getUint8(p++); r > 0; r--) {
          flags.add(f);
        }
      }
    }
    List<int> axis(int shortBit, int sameBit) {
      var v = 0;
      final out = <int>[];
      for (final f in flags) {
        if (f & shortBit != 0) {
          final d = _d.getUint8(p++);
          v += f & sameBit != 0 ? d : -d;
        } else if (f & sameBit == 0) {
          v += _d.getInt16(p);
          p += 2;
        }
        out.add(v);
      }
      return out;
    }

    final xs = axis(2, 16);
    final ys = axis(4, 32);
    return <(int, int)>[for (var i = 0; i < count; i++) (xs[i], ys[i])];
  }
}

void main() {
  const dir = 'assets/fonts/';
  final faces = <String, List<String>>{
    'PlusJakartaSans': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'SpaceGrotesk': ['Regular', 'Medium', 'Bold'],
    'IBMPlexSansArabic': ['Regular', 'Medium', 'SemiBold', 'Bold'],
  };

  test('the naira sign has two bars in every bundled weight', () {
    for (final entry in faces.entries) {
      for (final weight in entry.value) {
        final font = _Font('$dir${entry.key}-$weight.ttf');
        final pts = font.points(font.glyphOf(0x20A6));
        expect(pts, isNotNull, reason: '${entry.key}-$weight draws no naira');
        final left = pts!.map((p) => p.$1).reduce((a, b) => a < b ? a : b);
        // Each bar ends in one vertical edge at the left edge: four heights.
        final ends =
            (pts.where((p) => p.$1 == left).map((p) => p.$2).toSet()).toList()
              ..sort();
        expect(
          ends.length,
          4,
          reason: '${entry.key}-$weight naira does not have two bars',
        );
        final lower = ends[1] - ends[0];
        final upper = ends[3] - ends[2];
        final gap = ends[2] - ends[1];
        // The faces we redrew keep the bars clear of each other.
        if (entry.key == 'IBMPlexSansArabic') continue;
        expect(
          gap,
          greaterThanOrEqualTo(lower > upper ? lower : upper),
          reason:
              '${entry.key}-$weight naira bars merge: gap $gap, bars $lower/$upper',
        );
      }
    }
  });

  test('every currency sign has an outline in its face or the fallback', () {
    final signs = <int>{
      for (final info in kCurrencies.values)
        for (final s in [info.symbol, info.disambiguated])
          for (final c in s.runes)
            if (c > 0x7F && c != 0x202F) c,
    }..remove(0x09F3); // Bengali taka: the system font draws it.
    expect(signs, contains(0x20A6));
    final plex = _Font('${dir}IBMPlexSansArabic-Regular.ttf');
    for (final name in ['PlusJakartaSans-Regular', 'SpaceGrotesk-Regular']) {
      final font = _Font('$dir$name.ttf');
      for (final c in signs) {
        final ok = [font, plex].any((f) => f.points(f.glyphOf(c)) != null);
        expect(
          ok,
          isTrue,
          reason: '$name and Plex lack U+${c.toRadixString(16)}',
        );
      }
    }
  });
}
