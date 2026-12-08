import 'dart:typed_data';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/underline_select.dart';
import 'package:apparule/src/core/ui/whole_picture.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Element, Image, Scaffold, Theme;

/// The stricter C84 checks of the Live, Runways and Events family, beyond
/// the blank-column bands: a full-width header, cover or skeleton bar must
/// not let a centred phone column under it pass, a page that should fill
/// the window reaches its foot, buttons and fields keep their designed
/// size, and wide crops keep a person's head and garment.

/// The share of a page's content bands that must reach a side.
const double kEdgeShare = 0.6;

/// The height of one band of the page the reach is read over: a field, a
/// row of cards, a part of a picture.
const int _band = 100;

/// A band spanning this share of the room beside the rail reaches both
/// sides even when one end stands inside a pane (copy centred beside a
/// full-bleed picture).
const double _span = 0.88;

/// How far a page's content reaches across it, read in bands [_band] high:
/// the share of bands holding content whose content reaches within the
/// page margin of the left edge (or the rail) or of the right edge, or
/// spans [_span] of the room, rather than standing clear of both as a
/// centred column does.
///
/// `blankFoot` is the share of the window's height under the lowest
/// content: the empty band [measureEdgeReach]'s share never sees, since
/// it reads only bands that hold content.
typedef EdgeReach = ({double share, int bands, double blankFoot});

int _rgb(Color c) =>
    ((c.r * 255).round() << 16) |
    ((c.g * 255).round() << 8) |
    (c.b * 255).round();

/// Reads the window's pixels and measures how much of the content reaches
/// each side.
Future<EdgeReach> measureEdgeReach(WidgetTester tester) async {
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
  // A detail pane's own leading edge counts as a side: its content starts
  // at the pane's 16 px margin.
  final panes = <int>[
    for (final e in find.byType(PaneBack).evaluate())
      (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dx.round(),
  ];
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
  bool ground(int i) {
    for (final g in grounds) {
      if ((rgba[i] - ((g >> 16) & 0xFF)).abs() <= 2 &&
          (rgba[i + 1] - ((g >> 8) & 0xFF)).abs() <= 2 &&
          (rgba[i + 2] - (g & 0xFF)).abs() <= 2) {
        return true;
      }
    }
    return false;
  }

  final allowed = AdaptiveMetrics.pageMargin(width.toDouble()) + 2;
  final room = width - start;
  var bands = 0;
  var reaching = 0;
  var lowest = -1;
  for (var top = 0; top < height; top += _band) {
    var first = width;
    var last = -1;
    for (var y = top; y < top + _band && y < height; y++) {
      for (var x = start; x < width; x++) {
        if (!ground((y * width + x) * 4)) {
          if (x < first) first = x;
          if (x > last) last = x;
          if (y > lowest) lowest = y;
        }
      }
    }
    if (last < 0) continue;
    bands++;
    // A band is a centred column when its content stands clear of both
    // margins; a list pane, a picture or a field reaching either side
    // belongs to a layout that fills the window.
    final reaches =
        first <= start + allowed ||
        last >= width - allowed ||
        panes.any((p) => first >= p && first <= p + 16 + 2);
    if (reaches || last - first >= room * _span) reaching++;
  }
  return (
    share: reaching / (bands == 0 ? 1 : bands),
    bands: bands,
    blankFoot: lowest < 0 ? 1.0 : (height - 1 - lowest) / height,
  );
}

/// The most of the window's height a page that fills the window (a form
/// beside its picture, the Runways sections) leaves blank under its
/// lowest content.
const double kMostBlankFoot = 0.15;

/// Fails when the page's content stops short of the window's foot,
/// leaving more than [kMostBlankFoot] of the height blank under it: a
/// form or a row of tiles in the top of an otherwise empty page.
Future<void> expectFillsToFoot(
  WidgetTester tester, {
  required String reason,
}) async {
  final reach = await measureEdgeReach(tester);
  expect(reach.bands, greaterThan(0), reason: '$reason: read no content');
  expect(
    reach.blankFoot,
    lessThanOrEqualTo(kMostBlankFoot),
    reason:
        '$reason: the lowest ${(reach.blankFoot * 100).round()}% of the '
        'window is blank under the content',
  );
}

/// The widest share of the window a field runs to: past it the phone's
/// form is stretched across the page.
const double kWidestField = 0.6;

/// Fails when a text field or a select runs past [kWidestField] of the
/// window's width. Returns how many fields it read.
int expectFieldsAtDesignedWidth(
  WidgetTester tester, {
  required String reason,
}) {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  final fields = <Element>[
    ...find.byType(AppTextField).evaluate(),
    ...find.byType(UnderlineSelect).evaluate(),
  ];
  var read = 0;
  for (final element in fields) {
    final box = element.renderObject as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) continue;
    read++;
    expect(
      box.size.width,
      lessThanOrEqualTo(window.width * kWidestField + 0.5),
      reason:
          '$reason: a ${element.widget.runtimeType} is '
          '${box.size.width.round()} px wide, stretched across the '
          '${window.width.round()} px window',
    );
  }
  return read;
}

/// Fails when less than [kEdgeShare] of the page's bands of content reach
/// a side: a centred column under a full-width header or cover.
Future<void> expectContentReachesEdges(
  WidgetTester tester, {
  required String reason,
}) async {
  final reach = await measureEdgeReach(tester);
  expect(reach.bands, greaterThan(0), reason: '$reason: read no content');
  expect(
    reach.share,
    greaterThanOrEqualTo(kEdgeShare),
    reason:
        '$reason: only ${(reach.share * 100).round()}% of the page reaches '
        'a margin (the rest is a centred column)',
  );
}

/// Fails when a button on the page is stretched past its designed size.
/// Returns how many buttons it read.
int expectButtonsAtDesignedSize(WidgetTester tester, {required String reason}) {
  final buttons = find.byType(Button).evaluate().toList();
  for (final element in buttons) {
    final box = element.renderObject! as RenderBox;
    if (!box.hasSize || !box.attached) continue;
    final label = (element.widget as Button).label;
    expect(
      box.size.width,
      lessThanOrEqualTo(LiveLayout.maxButtonWidth + 0.5),
      reason:
          '$reason: "$label" is ${box.size.width.round()} px wide, '
          'stretched past ${LiveLayout.maxButtonWidth.round()}',
    );
  }
  return buttons.length;
}

/// The least share of a photo's height a wide crop keeps: under it a
/// standing figure loses its garment, or a portrait its face, to the band.
const double kLeastKeptHeight = 0.3;

/// Fails when a cover-fitted photo is cropped to a wide band without
/// keeping the top of the picture (a fashion photo's head), when a wide
/// crop keeps less than [kLeastKeptHeight] of the photo's height (read
/// from the decoded picture), when the iPad event band does not show its
/// photo whole, or when a Live Tile is not portrait. Returns how many
/// photos and tiles it read.
int expectCropsKeepHeads(WidgetTester tester, {required String reason}) {
  var read = 0;
  // The event band on the iPad is far wider than any photo: it shows the
  // photo whole (C84), so neither a face nor the garment is cut.
  for (final element in find.byType(EventCover).evaluate()) {
    final cover = element.widget as EventCover;
    final box = element.renderObject as RenderBox?;
    if (cover.cover == null || box == null || !box.hasSize) continue;
    read++;
    expect(
      find
          .descendant(
            of: find.byWidget(cover),
            matching: find.byType(WholePicture),
          )
          .evaluate()
          .isNotEmpty,
      isTrue,
      reason:
          '$reason: the ${box.size.width.round()} by '
          '${box.size.height.round()} event band crops its photo instead '
          'of showing it whole',
    );
  }
  for (final element in find.byType(Image).evaluate()) {
    final image = element.widget as Image;
    if (image.fit != BoxFit.cover) continue;
    // A whole picture's blurred fill is a backdrop, not a crop.
    final inWhole = find
        .ancestor(of: find.byWidget(image), matching: find.byType(WholePicture))
        .evaluate()
        .isNotEmpty;
    if (inWhole) continue;
    final box = element.renderObject as RenderBox?;
    if (box == null || !box.hasSize || box.size.height < 40) continue;
    final aspect = box.size.width / box.size.height;
    if (aspect < 1.3) continue;
    read++;
    final focused =
        find
            .ancestor(
              of: find.byWidget(image),
              matching: find.byType(FocusPhoto),
            )
            .evaluate()
            .isNotEmpty ||
        (image.alignment.resolve(TextDirection.ltr).y <= -0.5);
    expect(
      focused,
      isTrue,
      reason:
          '$reason: a ${box.size.width.round()} by '
          '${box.size.height.round()} photo crops from its centre, so a '
          "standing figure's head is cut off",
    );
    if (box case final RenderImage render) {
      final picture = render.image;
      if (picture != null) {
        final scale =
            (box.size.width / picture.width) >
                (box.size.height / picture.height)
            ? box.size.width / picture.width
            : box.size.height / picture.height;
        final kept = box.size.height / scale / picture.height;
        expect(
          kept,
          greaterThanOrEqualTo(kLeastKeptHeight),
          reason:
              '$reason: a ${box.size.width.round()} by '
              '${box.size.height.round()} crop keeps '
              "${(kept * 100).round()}% of its photo's height",
        );
      }
    }
  }
  for (final element in find.byType(LiveTile).evaluate()) {
    final box = element.renderObject! as RenderBox;
    read++;
    expect(
      box.size.height / box.size.width,
      greaterThanOrEqualTo(1 / LiveLayout.widestTileAspect - 0.01),
      reason:
          '$reason: a Live Tile is ${box.size.width.round()} by '
          '${box.size.height.round()}, cut to a landscape shape',
    );
  }
  return read;
}
