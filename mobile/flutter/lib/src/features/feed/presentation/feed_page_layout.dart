import 'package:apparule/src/core/ui/adaptive/window_class.dart';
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

  /// The gap between two Home posts.
  static const double rowGap = 16;
}
