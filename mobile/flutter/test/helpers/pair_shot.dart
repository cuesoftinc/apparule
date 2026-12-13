import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scratch: writes the frame on screen to [path] as a PNG.
Future<ui.Image> frameImage(WidgetTester tester) async {
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final size = tester.view.physicalSize;
  return (await tester.runAsync(() => layer.toImage(Offset.zero & size)))!;
}

/// Joins two frames side by side with a 24 gap and writes the PNG.
Future<void> writePair(
  WidgetTester tester,
  ui.Image left,
  ui.Image right,
  String path,
) async {
  final w = left.width + right.width + 24;
  final h = left.height > right.height ? left.height : right.height;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)
    ..drawRect(
      Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      Paint()..color = const Color(0xFFFF00FF),
    )
    ..drawImage(left, Offset.zero, Paint())
    ..drawImage(right, Offset(left.width + 24, 0), Paint());
  final img = rec.endRecording().toImageSync(w, h);
  final data = (await tester.runAsync(
    () => img.toByteData(format: ui.ImageByteFormat.png),
  ))!;
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(data.buffer.asUint8List());
}
