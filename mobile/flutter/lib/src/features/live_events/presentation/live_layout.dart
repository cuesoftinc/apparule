import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// Marks a list drawn as the list pane of a list-and-detail page (Events,
/// Fashion Weeks): its rows open in the detail pane beside it and its
/// content keeps the pane's own 20 px sides.
class LiveListPane extends InheritedWidget {
  const LiveListPane({
    required this.onEvent,
    required this.onWeek,
    required super.child,
    super.key,
  });

  final ValueChanged<String>? onEvent;
  final ValueChanged<String>? onWeek;

  static LiveListPane? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LiveListPane>();

  @override
  bool updateShouldNotify(LiveListPane oldWidget) => false;
}

/// The whole-screen measures of the live and event pages on medium and
/// expanded windows (C84): a page runs from the rail (or the window's left
/// edge) to the right edge with its content inside the page margin, grids
/// take as many columns as the width holds, and a phone keeps its own
/// 16 px sides untouched.
abstract final class LiveLayout {
  /// The side margin of the list pane beside a detail.
  static const double paneMargin = 20;

  /// The phone parts' own side inset (headers, chips, section heads).
  static const double partInset = AppSpaceTokens.s16;

  /// The gap between two cards of a grid.
  static const double gridGap = AppSpaceTokens.s24;

  /// The gap between two Live Tiles.
  static const double tileGap = AppSpaceTokens.s12;

  /// The narrowest a Live Tile grows to before a row drops a column.
  static const double minTile = 200;

  /// The phone tile: 170 by 260.
  static const double phoneTileHeight = 260;

  /// The tallest an iPad Live Tile grows (it stays near square, as the
  /// iPad Runways frame's 258 by 260 tiles do).
  static const double maxTileHeight = 320;

  /// The narrowest an event row or a person row grows to in a grid.
  static const double minRow = 280;

  /// The narrowest a fashion week card grows to in a grid.
  static const double minWeek = 300;

  /// The widest a detail page's body takes one column; wider bodies set
  /// the details beside the About and the host.
  static const double twoColumnMin = 720;

  /// The live viewer's chat and composer and a page's single buttons keep
  /// this measure inside a layout that fills the screen.
  static const double controlsWidth = 440;

  /// Whether the window takes the iPad layouts.
  static bool wide(BuildContext context) => !context.windowClass.isCompact;

  /// Whether the page is drawn as the list pane beside a detail.
  static bool inListPane(BuildContext context) =>
      LiveListPane.maybeOf(context) != null;

  /// The page's side margin: 16 on a phone and in a detail pane (the iPad
  /// Event and Fashion Week frames), 20 in a list pane, the iPad page margin
  /// elsewhere.
  static double margin(BuildContext context) {
    if (!wide(context) || PaneBack.inPane(context)) return AppSpaceTokens.s16;
    if (inListPane(context)) return paneMargin;
    return AdaptiveMetrics.pageMargin(context.windowSize.width);
  }

  /// How far a phone part with its own 16 px sides is inset so its
  /// content meets [margin].
  static double inset(BuildContext context) => margin(context) - partInset;

  /// How many columns of at least [min] fit across [width] with [gap]
  /// between them, from [least] to [most].
  static int columns(
    double width, {
    required double min,
    double gap = gridGap,
    int least = 1,
    int most = 6,
  }) => ((width + gap) / (min + gap)).floor().clamp(least, most);

  /// The width of one of [count] columns across [width].
  static double cell(double width, int count, {double gap = gridGap}) =>
      count <= 1 ? width : (width - gap * (count - 1)) / count;

  /// A Live Tile's height for its [width]: 260 on the phone, near square
  /// on the iPad frames.
  static double tileHeight(BuildContext context, double width) => wide(context)
      ? math.min(math.max(width, phoneTileHeight), maxTileHeight)
      : phoneTileHeight;
}

/// Lays [children] out in rows of [columns] equal cells [gap] apart, each
/// row as tall as its tallest cell: the iPad grids of event rows, people
/// and fashion weeks.
class LiveGrid extends StatelessWidget {
  const LiveGrid({
    required this.columns,
    required this.children,
    this.gap = LiveLayout.gridGap,
    this.runGap = 0,
    super.key,
  });

  final int columns;
  final List<Widget> children;
  final double gap;
  final double runGap;

  @override
  Widget build(BuildContext context) {
    if (columns <= 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: runGap,
        children: children,
      );
    }
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: gap,
          children: <Widget>[
            for (var j = i; j < i + columns; j++)
              Expanded(
                child: j < children.length
                    ? children[j]
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: runGap,
      children: rows,
    );
  }
}
