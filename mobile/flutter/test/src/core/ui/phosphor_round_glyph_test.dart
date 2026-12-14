import 'dart:collection';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Every PhosphorRound glyph against its Phosphor Regular source
// (test/fixtures/PhosphorRegularSubset.ttf, the unrounded cut of the same code
// points). tool/phosphor_round.py only rounds inside corners, so a shipped
// glyph keeps the source's strokes and counters and gains ink only within a
// fillet of the source. The pathops build it replaced put a lump on the gear,
// filled the microphone and the grid, and ran the calendar's 12 into its frame.

const double _size = 96;
const int _box = 160;

/// Bit mask of the glyph's ink, true where the white glyph covers a pixel.
Future<List<bool>> _ink(WidgetTester tester, int code, String family) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: Container(
            width: _box.toDouble(),
            height: _box.toDouble(),
            color: const Color(0xFF000000),
            alignment: Alignment.center,
            child: Text(
              String.fromCharCode(code),
              style: TextStyle(
                inherit: false,
                fontFamily: family,
                fontSize: _size,
                height: 1,
                color: const Color(0xFFFFFFFF),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = (await tester.runAsync(boundary.toImage))!;
  final data = (await tester.runAsync(image.toByteData))!;
  return List<bool>.generate(
    _box * _box,
    (i) => data.getUint8(i * 4) > 127,
  );
}

/// Centre of the ink's bounding box, in pixels.
(int, int) _boxCentre(List<bool> m) {
  var x0 = _box;
  var y0 = _box;
  var x1 = -1;
  var y1 = -1;
  for (var i = 0; i < m.length; i++) {
    if (!m[i]) continue;
    final x = i % _box;
    final y = i ~/ _box;
    if (x < x0) x0 = x;
    if (x > x1) x1 = x;
    if (y < y0) y0 = y;
    if (y > y1) y1 = y;
  }
  expect(x1, greaterThanOrEqualTo(0), reason: 'glyph has no ink');
  return ((x0 + x1) ~/ 2, (y0 + y1) ~/ 2);
}

List<bool> _shift(List<bool> m, int dx, int dy) {
  final out = List<bool>.filled(m.length, false);
  for (var i = 0; i < m.length; i++) {
    if (!m[i]) continue;
    final x = i % _box + dx;
    final y = i ~/ _box + dy;
    if (x >= 0 && x < _box && y >= 0 && y < _box) out[y * _box + x] = true;
  }
  return out;
}

/// Connected regions of [value] pixels with at least [minSize] pixels; ink
/// joins diagonally, background only edge to edge.
int _regions(List<bool> m, {required bool value, int minSize = 1}) {
  final seen = List<bool>.filled(m.length, false);
  final steps = value
      ? const <(int, int)>[
          (1, 0), (-1, 0), (0, 1), (0, -1), //
          (1, 1), (1, -1), (-1, 1), (-1, -1),
        ]
      : const <(int, int)>[(1, 0), (-1, 0), (0, 1), (0, -1)];
  var count = 0;
  for (var start = 0; start < m.length; start++) {
    if (seen[start] || m[start] != value) continue;
    var size = 0;
    final queue = Queue<int>()..add(start);
    seen[start] = true;
    while (queue.isNotEmpty) {
      final i = queue.removeFirst();
      size++;
      final x = i % _box;
      final y = i ~/ _box;
      for (final (dx, dy) in steps) {
        final nx = x + dx;
        final ny = y + dy;
        if (nx < 0 || nx >= _box || ny < 0 || ny >= _box) continue;
        final n = ny * _box + nx;
        if (!seen[n] && m[n] == value) {
          seen[n] = true;
          queue.add(n);
        }
      }
    }
    if (size >= minSize) count++;
  }
  return count;
}

/// Pixels of [a] farther than two pixels (city block) from any ink of [b].
int _outside(List<bool> a, List<bool> b) {
  var count = 0;
  for (var i = 0; i < a.length; i++) {
    if (!a[i]) continue;
    final x = i % _box;
    final y = i ~/ _box;
    var near = false;
    for (var dy = -2; dy <= 2 && !near; dy++) {
      for (var dx = -2 + dy.abs(); dx <= 2 - dy.abs(); dx++) {
        final nx = x + dx;
        final ny = y + dy;
        if (nx >= 0 && nx < _box && ny >= 0 && ny < _box && b[ny * _box + nx]) {
          near = true;
          break;
        }
      }
    }
    if (!near) count++;
  }
  return count;
}

Future<void> _load(String family, String path) async {
  final loader = FontLoader(family)
    ..addFont(
      Future<ByteData>.value(
        ByteData.sublistView(File(path).readAsBytesSync()),
      ),
    );
  await loader.load();
}

void main() {
  testWidgets('PhosphorRound keeps every glyph of Phosphor Regular', (
    tester,
  ) async {
    await _load('PhosphorRound', 'assets/fonts/PhosphorRound.ttf');
    await _load('PhosphorSource', 'test/fixtures/PhosphorRegularSubset.ttf');
    final codes = File('tool/phosphor_codepoints.txt')
        .readAsStringSync()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .map((s) => int.parse(s, radix: 16))
        .toList();
    // Every regular icon the app names is in the cut.
    final named = RegExp(r'0x([0-9a-f]+),\s*fontFamily: _regular')
        .allMatches(File('lib/src/core/ui/app_icons.dart').readAsStringSync())
        .map((m) => int.parse(m.group(1)!, radix: 16));
    expect(named.where((c) => !codes.contains(c)), isEmpty);

    final broken = <String>[];
    for (final code in codes) {
      final source = await _ink(tester, code, 'PhosphorSource');
      var round = await _ink(tester, code, 'PhosphorRound');
      final (sx, sy) = _boxCentre(source);
      final (rx, ry) = _boxCentre(round);
      round = _shift(round, sx - rx, sy - ry);
      final strokes = (
        _regions(source, value: true),
        _regions(round, value: true),
      );
      // Background pockets under 12 px are anti-aliasing at acute tips.
      final counters = (
        _regions(source, value: false, minSize: 12),
        _regions(round, value: false, minSize: 12),
      );
      final added = _outside(round, source);
      final lost = _outside(source, round);
      if (strokes.$1 != strokes.$2 ||
          counters.$1 != counters.$2 ||
          added > 16 ||
          lost > 16) {
        broken.add(
          'U+${code.toRadixString(16).toUpperCase()}: strokes $strokes, '
          'counters $counters, added $added px, lost $lost px',
        );
      }
    }
    expect(broken, isEmpty, reason: 'rebuild with tool/phosphor_round.py');
  });
}
