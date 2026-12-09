import 'dart:math' as math;

import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// The whole-screen measures of the feed and discovery pages on medium and
/// expanded windows (C84): the page runs from the rail to the window's right
/// edge, its content inside [AdaptiveMetrics.pageMargin] at both sides.
abstract final class FeedPageLayout {
  /// The page's side margin inside the region beside the rail.
  static double margin(BuildContext context) =>
      AdaptiveMetrics.pageMargin(context.windowSize.width);

  /// A phone part that keeps its own 16 px sides (the story tray, the
  /// search field row, the section heads) sits this far in, so its content
  /// lines up with the page margin.
  static double phoneInset(BuildContext context) => margin(context) - 16;

  /// The Home feed column at its widest: the web feed's 630
  /// (`FeedView.tsx`, max-w-[630px]).
  static const double feedMaxWidth = 630;

  /// The side column beside the Home feed: the web's 320
  /// (`FeedSidebar.tsx`, w-80).
  static const double sideWidth = 320;

  /// The window width the side column shows from: the web's lg, 1024.
  static const double sideFrom = 1024;

  /// The window width the gap beside the side column widens from: the
  /// web's xl, 1280.
  static const double wideGapFrom = 1280;

  /// The gap between the feed and the side column: the web's 32 (lg:gap-8)
  /// under [wideGapFrom], 64 (gap-16) from it.
  static double sideGap(double windowWidth) =>
      windowWidth >= wideGapFrom ? 64 : 32;

  /// The side padding that centres a stream column (C121) of at most
  /// [feedMaxWidth] in a region [region] wide, never under [margin]: the
  /// one rule every stream (feed, people, orders, events, results) takes
  /// its width from on a medium or expanded window.
  static double streamSide(double region, {double margin = 0}) =>
      math.max(margin, (region - feedMaxWidth) / 2);

  /// The gap between two posts in the Home feed column.
  static const double postGap = 16;

  /// Home's columns in a region [region] wide (C121): one feed column at
  /// most [feedMaxWidth] wide, centred inside the page margins; from
  /// [sideFrom] the side column stands beside it, the pair centred, and the
  /// feed narrows to fit beside it as the web's does.
  static HomeColumns homeColumns({
    required double windowWidth,
    required double region,
  }) {
    final margin = AdaptiveMetrics.pageMargin(windowWidth);
    final content = math.max(0, region - 2 * margin).toDouble();
    if (windowWidth < sideFrom) {
      final feed = math.min(feedMaxWidth, content);
      return HomeColumns(
        left: margin + (content - feed) / 2,
        feed: feed,
        gap: 0,
        side: 0,
      );
    }
    final gap = sideGap(windowWidth);
    final feed = math.min(feedMaxWidth, content - gap - sideWidth);
    final total = feed + gap + sideWidth;
    return HomeColumns(
      left: margin + (content - total) / 2,
      feed: feed,
      gap: gap,
      side: sideWidth,
    );
  }
}

/// Where Home's columns stand in the region beside the rail: the feed
/// column from [left], [feed] wide, then (from 1024) [gap] and the [side]
/// column.
@immutable
class HomeColumns {
  const HomeColumns({
    required this.left,
    required this.feed,
    required this.gap,
    required this.side,
  });

  final double left;
  final double feed;
  final double gap;

  /// The side column's width; 0 where it does not show.
  final double side;

  bool get hasSide => side > 0;

  /// The feed and the side column with the gap between them.
  double get total => feed + gap + side;

  /// The room right of the columns in a region [region] wide.
  double rightOf(double region) => region - left - total;

  /// The room right of the feed column in a region [region] wide.
  double rightOfFeed(double region) => region - left - feed;
}

/// [child] as a stream column (C121): at most [FeedPageLayout.feedMaxWidth]
/// wide, centred in the room it has, so a stream is one column at every
/// window width.
class StreamColumn extends StatelessWidget {
  const StreamColumn({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: FeedPageLayout.feedMaxWidth),
      child: child,
    ),
  );
}
