import 'dart:typed_data';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, Element, InputDecorator, Scaffold, Theme;

/// The six iPad windows the capture, creation and player pages are checked
/// at (C84): iPad mini, iPad Air and the 12.9 inch iPad Pro, each in
/// portrait and landscape.
const List<({String name, Size size})> sixIpadSizes =
    <({String name, Size size})>[
      (name: '744x1133', size: Size(744, 1133)),
      (name: '1133x744', size: Size(1133, 744)),
      (name: '820x1180', size: Size(820, 1180)),
      (name: '1180x820', size: Size(1180, 820)),
      (name: '1024x1366', size: Size(1024, 1366)),
      (name: '1366x1024', size: Size(1366, 1024)),
    ];

/// The side of one cell of the blank-area grid.
const int blankCell = 24;

/// How many cells of blank a cell must have on every side to count: a
/// patch counts only where it is at least five cells (120 px) across, so
/// page margins and the gaps between parts never do.
const int blankDepth = 2;

/// The largest deep empty patch of ground a page may leave, as a share of
/// the window: a centred card with blank sides, an empty half-pane or a
/// band above and below a block is larger.
const double maxBlankShare = 0.04;

/// The largest run of deep blank cells (see [blankDepth]) showing only the
/// app's grounds (Surface, Ground, Immersive), joined side to side,
/// wherever it sits in the window.
typedef BlankArea = ({int cells, Rect box, int total});

int _rgb(Color c) =>
    ((c.r * 255).round() << 16) |
    ((c.g * 255).round() << 8) |
    (c.b * 255).round();

bool _groundCell(
  Uint8List rgba,
  int width,
  int x0,
  int y0,
  int x1,
  int y1,
  List<int> grounds,
) {
  var samples = 0;
  var other = 0;
  for (var y = y0; y < y1; y += 3) {
    for (var x = x0; x < x1; x += 3) {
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
  }
  return other * 100 <= samples;
}

/// The whole box [text] is typed in: its decorated field (border and
/// padding included) where it has one.
Element _fieldOf(Element text) {
  Element? field;
  text.visitAncestorElements((ancestor) {
    if (ancestor.widget is InputDecorator) field = ancestor;
    return field == null;
  });
  return field ?? text;
}

/// Reads the window's pixels and finds its largest blank patch.
Future<BlankArea> measureBlankArea(WidgetTester tester) async {
  final colors = Theme.of(
    tester.element(find.byType(Scaffold).first),
  ).extension<AppColors>()!;
  final grounds = <int>{
    _rgb(colors.bgSurface),
    _rgb(colors.bgGround),
    _rgb(colors.bgImmersive),
  }.toList();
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
  // A text box is where the person writes (a caption grown to its pane): a
  // control, never empty ground, however little is typed in it yet.
  final boxes = <Rect>[
    for (final element in find.byType(EditableText).evaluate())
      if (_fieldOf(element).renderObject case final RenderBox box?
          when box.hasSize)
        box.localToGlobal(Offset.zero) & box.size,
  ];
  final cols = width ~/ blankCell;
  final rows = height ~/ blankCell;
  final blank = List<bool>.filled(cols * rows, false);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      final cell = Rect.fromLTWH(
        (c * blankCell).toDouble(),
        (r * blankCell).toDouble(),
        blankCell.toDouble(),
        blankCell.toDouble(),
      );
      if (boxes.any((box) => box.overlaps(cell))) continue;
      blank[r * cols + c] = _groundCell(
        rgba,
        width,
        c * blankCell,
        r * blankCell,
        (c + 1) * blankCell,
        (r + 1) * blankCell,
        grounds,
      );
    }
  }
  final deep = List<bool>.filled(cols * rows, false);
  for (var r = blankDepth; r < rows - blankDepth; r++) {
    for (var c = blankDepth; c < cols - blankDepth; c++) {
      var all = true;
      for (var dr = -blankDepth; dr <= blankDepth && all; dr++) {
        for (var dc = -blankDepth; dc <= blankDepth; dc++) {
          if (!blank[(r + dr) * cols + c + dc]) {
            all = false;
            break;
          }
        }
      }
      deep[r * cols + c] = all;
    }
  }
  final seen = List<bool>.filled(cols * rows, false);
  var best = 0;
  var bestBox = Rect.zero;
  for (var start = 0; start < blank.length; start++) {
    if (!deep[start] || seen[start]) continue;
    final stack = <int>[start];
    seen[start] = true;
    var count = 0;
    var minC = cols;
    var minR = rows;
    var maxC = 0;
    var maxR = 0;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      count++;
      final r = i ~/ cols;
      final c = i % cols;
      if (c < minC) minC = c;
      if (c > maxC) maxC = c;
      if (r < minR) minR = r;
      if (r > maxR) maxR = r;
      for (final (dr, dc) in const <(int, int)>[
        (0, 1),
        (0, -1),
        (1, 0),
        (-1, 0),
      ]) {
        final nr = r + dr;
        final nc = c + dc;
        if (nr < 0 || nc < 0 || nr >= rows || nc >= cols) continue;
        final j = nr * cols + nc;
        if (deep[j] && !seen[j]) {
          seen[j] = true;
          stack.add(j);
        }
      }
    }
    if (count > best) {
      best = count;
      bestBox = Rect.fromLTRB(
        (minC * blankCell).toDouble(),
        (minR * blankCell).toDouble(),
        ((maxC + 1) * blankCell).toDouble(),
        ((maxR + 1) * blankCell).toDouble(),
      );
    }
  }
  return (
    cells: best,
    box: bestBox.inflate((blankDepth * blankCell).toDouble()),
    total: cols * rows,
  );
}

/// Fails when the page leaves an empty patch of ground larger than
/// [maxBlankShare] of the window anywhere: beside a centred card, inside a
/// pane, above or below a block (C84).
Future<void> expectNoBlankArea(WidgetTester tester, {String? reason}) async {
  final area = await measureBlankArea(tester);
  final share = area.cells / area.total;
  expect(
    share,
    lessThanOrEqualTo(maxBlankShare),
    reason:
        '${reason == null ? '' : '$reason: '}an empty patch of '
        '${(share * 100).toStringAsFixed(1)}% of the window at ${area.box}, '
        'more than ${(maxBlankShare * 100).round()}%',
  );
}
