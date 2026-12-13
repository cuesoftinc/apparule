import 'dart:math' as math;
import 'dart:typed_data';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold, Theme, WidgetsApp;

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
  var other = 0;
  for (var y = 0; y < height; y += 2) {
    final i = (y * width + x) * 4;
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
  // A thin glyph (a 12 px icon stroke) is content: more than two samples off
  // the ground mark the column.
  const limit = 2;
  return other <= limit;
}

int _rgb(Color c) =>
    ((c.r * 255).round() << 16) |
    ((c.g * 255).round() << 8) |
    (c.b * 255).round();

/// The one of [grounds] most of column [x] shows: the ground a band at
/// that edge stands on.
int _edgeGround(
  Uint8List rgba,
  int width,
  int height,
  int x,
  List<int> grounds,
) {
  var best = grounds.first;
  var most = -1;
  for (final g in grounds) {
    var count = 0;
    for (var y = 0; y < height; y += 2) {
      final i = (y * width + x) * 4;
      if ((rgba[i] - ((g >> 16) & 0xFF)).abs() <= 2 &&
          (rgba[i + 1] - ((g >> 8) & 0xFF)).abs() <= 2 &&
          (rgba[i + 2] - (g & 0xFF)).abs() <= 2) {
        count++;
      }
    }
    if (count > most) {
      most = count;
      best = g;
    }
  }
  return best;
}

/// Reads the window's pixels and measures its blank bands: the runs of
/// columns at each edge showing only the ground that edge stands on, so a
/// card of another ground reaching the edge counts as content. Only a test
/// that turns the debug banner off ([WidgetsApp.debugAllowBannerOverride])
/// reads its right band: the banner's ribbon at the top right corner reads
/// as content and hides any band there.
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
  final leftGround = <int>[_edgeGround(rgba, width, height, start, grounds)];
  // The rail's own shadow may spill [_edgeSlack] px past its box (the
  // engine draws the blur's edge on some hosts only): it is not page content.
  var left = math.min(_edgeSlack, width - start);
  for (var x = start + left; x < width; x++) {
    if (!_blankColumn(rgba, width, height, x, leftGround)) break;
    left++;
  }
  final rightGround = <int>[
    _edgeGround(rgba, width, height, width - 1, grounds),
  ];
  var right = 0;
  for (var x = width - 1; x >= start; x--) {
    if (!_blankColumn(rgba, width, height, x, rightGround)) break;
    right++;
  }
  return (left: left, right: right, start: start);
}

/// The tallest run of rows across the region beside the rail (from the
/// rail's right edge to the window's) showing only the app's grounds, with
/// content both above and below it: the empty band between a page's parts
/// and its pinned buttons, or above and below a block standing in the
/// middle. The run under the page's last part is not counted (a short page
/// ends there).
typedef BlankRows = ({int rows, int top});

bool _blankRow(
  Uint8List rgba,
  int width,
  int start,
  int y,
  List<int> grounds,
) {
  var samples = 0;
  var other = 0;
  for (var x = start; x < width; x += 2) {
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

/// Reads the window's pixels and measures its tallest inner blank band of
/// rows ([BlankRows]).
Future<BlankRows> measureBlankRows(WidgetTester tester) async {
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
  var best = 0;
  var bestTop = 0;
  var run = 0;
  var seenContent = false;
  for (var y = 0; y < height; y++) {
    if (_blankRow(rgba, width, start, y, grounds)) {
      if (seenContent) run++;
      continue;
    }
    if (run > best) {
      best = run;
      bestTop = y - run;
    }
    run = 0;
    seenContent = true;
  }
  return (rows: best, top: bestTop);
}

/// The tallest inner blank band a page that fills the window may leave: a
/// section gap, a bar's clearance and a little; an empty band above pinned
/// buttons or around a block is taller (C84).
const int maxBlankRows = 200;

/// Fails when the page leaves a blank band wider than its outer margin
/// ([AdaptiveMetrics.pageMargin]) at either side of the window, or beside
/// the rail: the phone layout lifted into a column or a centred card (C84);
/// or an inner band of blank rows across the region taller than
/// [maxBlankRows] between its parts ([measureBlankRows]).
///
/// [right] false leaves the right band to the caller: a page whose Figma
/// master centres its detail in the pane checks that centring instead.
///
/// [stream] marks the Home post feed (C121): ONE column at the feed's card
/// width, centred, so each side may be blank by the margin plus what the
/// column leaves of the region.
///
/// [rows] adds the inner band check; the You pages turn it on, other
/// families once their pages are checked against it.
///
/// [inset] is what a page's rows add inside the margin, where the shared
/// rows' 20 side inset sits in a pane that ends [AdaptiveMetrics.splitEndGap]
/// from the edge (a page of those rows passes 4 more than the old 16).
Future<void> expectWholeScreen(
  WidgetTester tester, {
  String? reason,
  bool right = true,
  bool rows = false,
  bool stream = false,
  double inset = 0,
}) async {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final bands = await measureBlankBands(tester);
  final spare = stream
      ? math.max(0, (window.width - bands.start - StreamLayout.maxWidth) / 2)
      : 0.0;
  final allowed =
      (AdaptiveMetrics.pageMargin(window.width) + _edgeSlack + spare + inset)
          .ceil();
  final where = reason == null ? '' : '$reason: ';
  expect(
    bands.left,
    lessThanOrEqualTo(allowed),
    reason:
        '${where}a ${bands.left} px blank band at the left (from x '
        '${bands.start}), more than the $allowed px margin',
  );
  if (rows) {
    final band = await measureBlankRows(tester);
    expect(
      band.rows,
      lessThanOrEqualTo(maxBlankRows),
      reason:
          '${where}a ${band.rows} px blank band across the region from y '
          '${band.top}, more than $maxBlankRows px',
    );
  }
  if (!right) return;
  expect(
    bands.right,
    lessThanOrEqualTo(allowed),
    reason:
        '${where}a ${bands.right} px blank band at the right, more than the '
        '$allowed px margin',
  );
}

/// Fails unless a Loading, Empty or Error state uses the whole region (C84):
/// the page's header reaches both edges of the region beside the rail, and
/// the [state] stands centred on the region, never in a phone-width column
/// with blank bands either side.
void expectRegionState(
  WidgetTester tester, {
  required Finder state,
  String? reason,
}) {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final margin = AdaptiveMetrics.pageMargin(window.width) + _edgeSlack;
  var start = 0.0;
  final rails = find.byType(AppSideRail);
  if (rails.evaluate().isNotEmpty) {
    final box = tester.renderObject<RenderBox>(rails.first);
    start = box.localToGlobal(Offset.zero).dx + box.size.width;
  }
  final where = reason == null ? '' : '$reason: ';
  final headers = find.byType(AppHeader).hitTestable();
  expect(headers, findsWidgets, reason: '${where}a header');
  final header = tester.getRect(headers.first);
  expect(
    header.left,
    lessThanOrEqualTo(start + margin),
    reason: '${where}the header starts at the region, not in a column',
  );
  expect(
    header.right,
    greaterThanOrEqualTo(window.width - margin),
    reason: '${where}the header reaches the right edge',
  );
  expect(state, findsWidgets, reason: '${where}the state');
  final centre = tester.getCenter(state.last).dx;
  expect(
    centre,
    closeTo((start + window.width) / 2, 2),
    reason: '${where}the state is centred on the region',
  );
}
