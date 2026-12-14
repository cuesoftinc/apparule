import 'package:apparule/src/core/data/me_read_cache.dart';
import 'package:apparule/src/core/paging/tick_spinner.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/scheduler.dart';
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
      MeReadCache.forgetAnswers();
      await refresh!();
    }

    final shell = CustomScrollView(
      controller: controller,
      reverse: reverse,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: <Widget>[
        // First, as the control needs to be: it reads the overscroll. Its
        // spinner is drawn one top inset lower, in the gap the pull opens
        // between the screen's top bar and the content.
        if (refresh != null)
          CupertinoSliverRefreshControl(
            onRefresh: refreshed,
            refreshTriggerPullDistance: triggerPull,
            refreshIndicatorExtent: holdExtent,
            builder: (context, mode, pulled, trigger, extent) =>
                Transform.translate(
                  offset: Offset(0, resolved.top),
                  child: KeyedSubtree(
                    key: const ValueKey('app-refresh-spinner'),
                    child: tickRefreshBuilder(
                      context,
                      mode,
                      pulled,
                      trigger,
                      extent,
                    ),
                  ),
                ),
          ),
        // The top inset scrolls with the content, so a bar that slides away
        // leaves no band behind.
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
    // Rows drawn here need a Material ancestor wherever the list is placed.
    final scroller = Material(type: MaterialType.transparency, child: shell);
    final onEnd = onNearEnd;
    // A scroll can end during layout (the content grew under the position);
    // the page is asked for once the frame is done, never while it builds.
    void ask() {
      if (onEnd == null) return;
      final phase = SchedulerBinding.instance.schedulerPhase;
      if (phase == SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) => onEnd());
      } else {
        onEnd();
      }
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (onEnd != null && n.depth == 0 && nearEnd(n.metrics)) ask();
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (onEnd != null && n.depth == 0 && nearEnd(n.metrics)) ask();
          return false;
        },
        child: scroller,
      ),
    );
  }
}
