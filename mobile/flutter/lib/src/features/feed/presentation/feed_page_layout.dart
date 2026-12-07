import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart' show photoGridGap;
import 'package:material_ui/material_ui.dart';

/// The whole-screen measures of the feed and discovery pages on medium and
/// expanded windows (C84): the page runs from the rail to the window's right
/// edge, its content inside [AdaptiveMetrics.pageMargin] at both sides,
/// never the phone screen in a centred column.
abstract final class FeedPageLayout {
  /// The page's side margin inside the region beside the rail.
  static double margin(BuildContext context) =>
      AdaptiveMetrics.pageMargin(context.windowSize.width);

  /// A phone part that keeps its own 16 px sides (the story tray, the
  /// search field row, the section heads) sits this far in, so its content
  /// lines up with the page margin.
  static double phoneInset(BuildContext context) => margin(context) - 16;

  /// The narrowest a Home card grows to before the grid drops a column.
  static const double minCardWidth = 300;

  /// The gap between two Home cards in a row.
  static const double cardGap = 24;

  /// The gap between two rows of Home cards.
  static const double rowGap = 16;

  /// Home's columns across [content]: two on an iPad mini, three once each
  /// card keeps [minCardWidth].
  static int feedColumns(double content) =>
      ((content + cardGap) / (minCardWidth + cardGap)).floor().clamp(2, 3);

  /// The narrowest a Discover tile grows to before the grid adds a column.
  static const double minTileWidth = 190;

  /// Discover's photo columns across [content]: three on an iPad mini in
  /// portrait up to six on the 12.9 inch iPad in landscape.
  static int gridColumns(double content) =>
      ((content + photoGridGap) / (minTileWidth + photoGridGap)).floor().clamp(
        3,
        6,
      );

  /// A Discover tile's height for its [cell] width, at the iPad frames'
  /// tile aspect.
  static double tileHeight(double cell) =>
      (cell / AdaptiveMetrics.tileAspect).roundToDouble();
}
