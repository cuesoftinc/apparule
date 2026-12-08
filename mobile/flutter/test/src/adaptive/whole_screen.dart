import 'dart:typed_data';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold, Theme;

/// The iPad windows every whole-screen page is checked at (C84): iPad mini
/// portrait and landscape, and the 12.9 inch iPad Pro portrait.
const List<({String name, Size size})> wholeScreenSizes =
    <({String name, Size size})>[
      (name: '744x1133', size: Size(744, 1133)),
      (name: '1133x744', size: Size(1133, 744)),
      (name: '1024x1366', size: Size(1024, 1366)),
    ];

/// The blank bands of the window at the left (from the rail's right edge)
/// and the right: runs of columns showing only the window's ground.
typedef BlankBands = ({int left, int right, int start});

/// Anti-aliasing at a content edge.
const int _edgeSlack = 2;

/// A column is blank when all but a sliver of its pixels are one of the
/// app's grounds (Surface, Ground, Immersive): a hairline or a lone row of
/// glyphs crossing it does not count as content.
bool _blankColumn(
  Uint8List rgba,
  int width,
  int height,
  int x,
  List<int> grounds,
) {
  var samples = 0;
  var other = 0;
  for (var y = 0; y < height; y += 2) {
    final i = (y * width + x) * 4;
    samples++;
    var ground = false;
    for (final g in grounds) {
      if ((rgba[i] - ((g >> 16) & 0xFF)).abs() <= 2 &&
          (rgba[i + 1] - ((g >> 8) & 0xFF)).abs() <= 2 &&
          (rgba[i + 2] - (g & 0xFF)).abs() <= 2) {
        ground = true;
        break;
      }
    }
    if (!ground) other++;
  }
  final limit = (samples * 0.01).ceil() < 3 ? 3 : (samples * 0.01).ceil();
  return other <= limit;
}

int _rgb(Color c) =>
    ((c.r * 255).round() << 16) |
    ((c.g * 255).round() << 8) |
    (c.b * 255).round();

/// Reads the window's pixels and measures its blank bands.
Future<BlankBands> measureBlankBands(WidgetTester tester) async {
  final colors = Theme.of(
    tester.element(find.byType(Scaffold).first),
  ).extension<AppColors>()!;
  final grounds = <int>{
    _rgb(colors.bgSurface),
    _rgb(colors.bgGround),
    _rgb(colors.bgImmersive),
  }.toList();
  var start = 0;
  final rails = find.byType(AppSideRail);
  if (rails.evaluate().isNotEmpty) {
    final box = tester.renderObject<RenderBox>(rails.first);
    start = (box.localToGlobal(Offset.zero).dx + box.size.width).ceil();
  }
  late Uint8List rgba;
  late int width;
  late int height;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size);
    width = image.width;
    height = image.height;
    rgba = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
  });
  var left = 0;
  for (var x = start; x < width; x++) {
    if (!_blankColumn(rgba, width, height, x, grounds)) break;
    left++;
  }
  var right = 0;
  for (var x = width - 1; x >= start; x--) {
    if (!_blankColumn(rgba, width, height, x, grounds)) break;
    right++;
  }
  return (left: left, right: right, start: start);
}

/// Fails when the page leaves a blank band wider than its outer margin
/// ([AdaptiveMetrics.pageMargin]) at either side of the window, or beside
/// the rail: the phone layout lifted into a column or a centred card (C84).
Future<void> expectWholeScreen(WidgetTester tester, {String? reason}) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final allowed = AdaptiveMetrics.pageMargin(window.width) + _edgeSlack;
  final bands = await measureBlankBands(tester);
  final where = reason == null ? '' : '$reason: ';
  expect(
    bands.left,
    lessThanOrEqualTo(allowed),
    reason:
        '${where}a ${bands.left} px blank band at the left (from x '
        '${bands.start}), more than the $allowed px margin',
  );
  expect(
    bands.right,
    lessThanOrEqualTo(allowed),
    reason:
        '${where}a ${bands.right} px blank band at the right, more than the '
        '$allowed px margin',
  );
}
