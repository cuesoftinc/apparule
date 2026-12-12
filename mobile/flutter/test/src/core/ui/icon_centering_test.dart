import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const int _chevronLeft = 0xe138;
const int _chevronRight = 0xe13a;
const int _chevronDown = 0xe136;
const int _chevronUp = 0xe13c;

/// Pixel bounding box of the red glyph against the centre of its 64 px disc.
Future<Offset> _offset(WidgetTester tester, int code, String family) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RepaintBoundary(
          key: key,
          child: Container(
            width: 64,
            height: 64,
            color: const Color(0xFFFFFFFF),
            child: Center(
              child: Text(
                String.fromCharCode(code),
                style: TextStyle(
                  inherit: false,
                  fontFamily: family,
                  fontSize: 28,
                  height: 1,
                  leadingDistribution: TextLeadingDistribution.even,
                  color: const Color(0xFFFF0000),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  const scale = 8.0;
  final image = (await tester.runAsync(
    () => boundary.toImage(pixelRatio: scale),
  ))!;
  final data = (await tester.runAsync(image.toByteData))!;
  var minX = image.width;
  var minY = image.height;
  var maxX = -1;
  var maxY = -1;
  for (var y = 0; y < image.height; y++) {
    for (var x = 0; x < image.width; x++) {
      final o = (y * image.width + x) * 4;
      if (data.getUint8(o) > 200 && data.getUint8(o + 1) < 100) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  return Offset(
    (minX + maxX + 1) / 2 / scale - 32,
    (minY + maxY + 1) / 2 / scale - 32,
  );
}

void main() {
  testWidgets('every glyph sits within 0.5 pt of its disc centre', (
    tester,
  ) async {
    for (final family in <String>['PhosphorRound', 'PhosphorFill']) {
      final loader = FontLoader(family)
        ..addFont(
          Future<ByteData>.value(
            ByteData.sublistView(
              File('assets/fonts/$family.ttf').readAsBytesSync(),
            ),
          ),
        );
      await loader.load();
    }
    final source = File('lib/src/core/ui/app_icons.dart').readAsStringSync();
    final glyphs = RegExp(
      r'0x([0-9a-f]+),\s*fontFamily: (_regular|_fill)',
    ).allMatches(source).toList();
    expect(glyphs.length, greaterThan(90));
    final off = <String>[];
    for (final m in glyphs) {
      final code = int.parse(m.group(1)!, radix: 16);
      // The four chevrons are optically weighted toward their point.
      if (<int>{
        _chevronLeft,
        _chevronRight,
        _chevronDown,
        _chevronUp,
      }.contains(code)) {
        continue;
      }
      final d = await _offset(
        tester,
        code,
        m.group(2) == '_fill' ? 'PhosphorFill' : 'PhosphorRound',
      );
      if (d.dx.abs() > 0.5 || d.dy.abs() > 0.5) off.add('0x${m.group(1)} $d');
    }
    expect(off, isEmpty);
  });
}
