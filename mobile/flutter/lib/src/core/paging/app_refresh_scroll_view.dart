import 'package:apparule/src/core/paging/tick_spinner.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:material_ui/material_ui.dart';

/// How far from the end a list asks for its next page: one screen ahead.
bool nearEnd(ScrollMetrics metrics) =>
    metrics.extentAfter < metrics.viewportDimension;

/// The scroll shell every feed, timeline and list uses: a [CustomScrollView]
/// with the one pull to refresh both platforms share (Instagram's tick
/// spinner) and a near-end trigger that fires one screen before the last row,
/// again each time the content grows while still near it.
///
/// [padding] is the content's base padding; the screen's header and bar
/// insets are added to it ([appScrollPadding]).
class AppRefreshScrollView extends StatelessWidget {
  const AppRefreshScrollView({
    required this.slivers,
    this.onRefresh,
    this.onNearEnd,
    this.padding = EdgeInsets.zero,
    this.controller,
    this.reverse = false,
    this.screenInsets = true,
    this.systemPadding = false,
    super.key,
  });

  /// The content slivers, with no refresh control and no outer padding.
  final List<Widget> slivers;

  /// Null where the list has nothing to re-read (a thread read from the
  /// bottom up).
  final Future<void> Function()? onRefresh;

  /// Called while the end is within one screen; null stops the asking.
  final VoidCallback? onNearEnd;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;
  final bool reverse;

  /// Whether the screen's header and bar insets are added to [padding]; off
  /// for a list that already stands clear of them.
  final bool screenInsets;

  /// Stands clear of the system padding the screen leaves, as a plain
  /// ListView with no padding of its own does (below a floating header).
  final bool systemPadding;

  @override
  Widget build(BuildContext context) {
    final system = MediaQuery.paddingOf(context);
    final resolved =
        (screenInsets
                ? appScrollPadding(context, padding)
                : systemPadding
                ? padding.add(
                    EdgeInsets.only(top: system.top, bottom: system.bottom),
                  )
                : padding)
            .resolve(Directionality.of(context));
    final refresh = onRefresh;
    Future<void> refreshed() async {
      AppHaptics.light();
      await refresh!();
    }

    final shell = CustomScrollView(
      controller: controller,
      reverse: reverse,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: <Widget>[
        // First, as the control needs to be: it reads the overscroll. The
        // content (stories row included) moves down with the pull; the top
        // bar is outside the scroll view and stays.
        if (refresh != null)
          CupertinoSliverRefreshControl(
            onRefresh: refreshed,
            refreshTriggerPullDistance: triggerPull,
            refreshIndicatorExtent: holdExtent,
            builder: tickRefreshBuilder,
          ),
        SliverPadding(
          padding: EdgeInsets.only(
            left: resolved.left,
            right: resolved.right,
            bottom: resolved.bottom,
          ),
          sliver: SliverMainAxisGroup(slivers: slivers),
        ),
      ],
    );
    // Rows drawn here need a Material ancestor wherever the list is placed.
    // The list starts under the screen's top bar, so the pull opens its gap
    // there (a spinner drawn under the bar would never show) and the content
    // moves down with it while the bar stays.
    final scroller = Padding(
      padding: EdgeInsets.only(top: resolved.top),
      child: Material(type: MaterialType.transparency, child: shell),
    );
    final ask = onNearEnd;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (ask != null && n.depth == 0 && nearEnd(n.metrics)) ask();
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (ask != null && n.depth == 0 && nearEnd(n.metrics)) ask();
          return false;
        },
        child: scroller,
      ),
    );
  }
}
