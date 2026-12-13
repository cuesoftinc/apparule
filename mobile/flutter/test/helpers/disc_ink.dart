import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Offsets in points of the icon's ink from the centre of the 64 pt disc
/// drawn inside the repaint boundary. [dx], [dy] is the centre of the ink
/// box and [mx], [my] the centre of the ink mass; a glyph looks centred when
/// its mass is, and its box stays near.
class DiscInk {
  const DiscInk(this.dx, this.dy, this.mx, this.my, this.png);
  final double dx;
  final double dy;
  final double mx;
  final double my;
  final Uint8List png;
  bool get centred =>
      mx.abs() <= 0.5 && my.abs() <= 0.5 && dx.abs() <= 3 && dy.abs() <= 3;
  @override
  String toString() =>
      'box ${dx.toStringAsFixed(2)},${dy.toStringAsFixed(2)} '
      'mass ${mx.toStringAsFixed(2)},${my.toStringAsFixed(2)}';
}

Finder get discFinder => find.byWidgetPredicate(
  (w) =>
      w is Container &&
      w.constraints?.minWidth == 64 &&
      w.constraints?.maxWidth == 64 &&
      w.decoration is BoxDecoration &&
      (w.decoration! as BoxDecoration).shape == BoxShape.circle,
);

Future<DiscInk> measureDisc(
  WidgetTester tester,
  GlobalKey boundaryKey, {
  double scale = 8,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final disc = tester.renderObject<RenderBox>(discFinder.first);
  final origin = boundary.globalToLocal(disc.localToGlobal(Offset.zero));
  final image = (await tester.runAsync(
    () => boundary.toImage(pixelRatio: scale),
  ))!;
  final data = (await tester.runAsync(image.toByteData))!;
  final png = (await tester.runAsync(
    () async => (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List(),
  ))!;
  int px(int x, int y) {
    final o = (y * image.width + x) * 4;
    return (data.getUint8(o) << 16) |
        (data.getUint8(o + 1) << 8) |
        data.getUint8(o + 2);
  }

  final x0 = (origin.dx * scale).round();
  final y0 = (origin.dy * scale).round();
  final size = (64 * scale).round();
  final bg = px(x0 + (8 * scale).round(), y0 + size ~/ 2);
  int dist(int a, int b) =>
      (((a >> 16) & 255) - ((b >> 16) & 255)).abs() +
      (((a >> 8) & 255) - ((b >> 8) & 255)).abs() +
      ((a & 255) - (b & 255)).abs();
  // Inside the disc only, so the page behind never counts as ink.
  var maxD = 0;
  final r = size / 2 - 3 * scale;
  bool inside(int x, int y) {
    final dx = x - size / 2;
    final dy = y - size / 2;
    return dx * dx + dy * dy <= r * r;
  }

  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (!inside(x, y)) continue;
      final d = dist(px(x0 + x, y0 + y), bg);
      if (d > maxD) maxD = d;
    }
  }
  var minX = size;
  var minY = size;
  var maxX = -1;
  var maxY = -1;
  var wSum = 0.0;
  var wx = 0.0;
  var wy = 0.0;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      if (!inside(x, y)) continue;
      final d = dist(px(x0 + x, y0 + y), bg);
      wSum += d;
      wx += d * (x + 0.5);
      wy += d * (y + 0.5);
      if (d * 2 > maxD) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0 || wSum == 0) {
    return DiscInk(double.nan, double.nan, double.nan, double.nan, png);
  }
  return DiscInk(
    (minX + maxX + 1) / 2 / scale - 32,
    (minY + maxY + 1) / 2 / scale - 32,
    wx / wSum / scale - 32,
    wy / wSum / scale - 32,
    png,
  );
}
