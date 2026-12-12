import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:flutter/cupertino.dart'
    show
        CupertinoActivityIndicator,
        CupertinoSliverRefreshControl,
        RefreshIndicatorMode;
import 'package:material_ui/material_ui.dart';

/// How far from the end a list asks for its next page: one screen ahead.
bool nearEnd(ScrollMetrics metrics) =>
    metrics.extentAfter < metrics.viewportDimension;

/// The scroll shell every feed, timeline and list uses: a [CustomScrollView]
/// with the platform's own pull to refresh (the Cupertino control on iOS, the
/// Material indicator on Android) and a near-end trigger that fires one screen
/// before the last row, again each time the content grows while still near it.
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

  @override
  Widget build(BuildContext context) {
    final ios = AppPlatform.resolve(context).isIos;
    final resolved =
        (screenInsets ? appScrollPadding(context, padding) : padding).resolve(
          Directionality.of(context),
        );
    final refresh = onRefresh;
    Future<void> refreshed() async {
      AppHaptics.light();
      await refresh!();
    }

    final view = CustomScrollView(
      controller: controller,
      reverse: reverse,
      physics: ios
          ? const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics())
          : const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        // First, as the Cupertino control needs to be: it reads the overscroll.
        if (ios && refresh != null)
          CupertinoSliverRefreshControl(
            onRefresh: refreshed,
            builder: _cupertinoIndicator,
          ),
        SliverToBoxAdapter(child: SizedBox(height: resolved.top)),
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
    final shell = !ios && refresh != null
        ? RefreshIndicator(
            onRefresh: refreshed,
            edgeOffset: resolved.top,
            child: view,
          )
        : view;
    final ask = onNearEnd;
    if (ask == null) return shell;
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n.depth == 0 && nearEnd(n.metrics)) ask();
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0 && nearEnd(n.metrics)) ask();
          return false;
        },
        child: shell,
      ),
    );
  }
}

Widget _cupertinoIndicator(
  BuildContext context,
  RefreshIndicatorMode mode,
  double pulled,
  double triggerDistance,
  double indicatorExtent,
) {
  final progress = (pulled / triggerDistance).clamp(0.0, 1.0);
  return Center(
    child:
        mode == RefreshIndicatorMode.refresh ||
            mode == RefreshIndicatorMode.armed
        ? const CupertinoActivityIndicator()
        : CupertinoActivityIndicator.partiallyRevealed(progress: progress),
  );
}
