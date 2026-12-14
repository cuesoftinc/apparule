import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// The foot of a paged list: [skeleton] (the rows or tiles the list is made
/// of, in its own layout) while the next page loads, a retry when it failed,
/// and nothing at the end (no "end of list" line). With a [gridDelegate] the
/// skeleton is [skeletonCount] tiles in the grid's own columns.
class PagedFooter<T> extends StatelessWidget {
  const PagedFooter({
    required this.state,
    required this.onRetry,
    required this.skeleton,
    this.gridDelegate,
    this.skeletonCount = 6,
    super.key,
  });

  final PagedState<T> state;
  final VoidCallback onRetry;
  final Widget skeleton;
  final SliverGridDelegate? gridDelegate;
  final int skeletonCount;

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (state.loadMoreError != null) {
      child = Center(
        child: Button(
          label: context.l10n.homeTryAgain,
          kind: ButtonKind.secondary,
          size: ButtonSize.sm,
          onPressed: onRetry,
        ),
      );
    } else if (state.loadingMore) {
      final grid = gridDelegate;
      if (grid != null) {
        return SliverGrid(
          gridDelegate: grid,
          delegate: SliverChildBuilderDelegate(
            (context, index) => skeleton,
            childCount: skeletonCount,
          ),
        );
      }
      return SliverToBoxAdapter(child: skeleton);
    } else {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: child,
      ),
    );
  }
}

/// A vertical list that pages: items from [state], the next page asked for one
/// screen before the end, the platform's pull to refresh, the footer.
/// [header] sits above the items inside the scroll; [reverse] puts the newest
/// at the bottom and the older pages above (a message thread), keeping the
/// reader's place as they load.
class PagedListView<T> extends StatelessWidget {
  const PagedListView({
    required this.state,
    required this.itemBuilder,
    required this.onLoadMore,
    required this.onRetry,
    required this.skeleton,
    this.onRefresh,
    this.header,
    this.separatorBuilder,
    this.padding = EdgeInsets.zero,
    this.reverse = false,
    this.screenInsets = true,
    this.systemPadding = false,
    this.controller,
    super.key,
  });

  final PagedState<T> state;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;
  final Widget Function(BuildContext context, int index)? separatorBuilder;
  final bool screenInsets;
  final bool systemPadding;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;

  /// The loaded rows' own loading layout, drawn under the last row while the
  /// next page loads.
  final Widget skeleton;
  final Future<void> Function()? onRefresh;
  final Widget? header;
  final EdgeInsetsGeometry padding;
  final bool reverse;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final separator = separatorBuilder;
    final count = state.items.length;
    return AppRefreshScrollView(
      controller: controller,
      reverse: reverse,
      padding: padding,
      screenInsets: screenInsets,
      systemPadding: systemPadding,
      onRefresh: onRefresh,
      onNearEnd: _asks(state) ? onLoadMore : null,
      slivers: <Widget>[
        if (header != null) SliverToBoxAdapter(child: header),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              if (separator == null) {
                return itemBuilder(context, state.items[index], index);
              }
              final item = index ~/ 2;
              return index.isEven
                  ? itemBuilder(context, state.items[item], item)
                  : separator(context, item);
            },
            childCount: separator == null
                ? count
                : (count * 2 - 1).clamp(0, count * 2),
          ),
        ),
        PagedFooter<T>(state: state, onRetry: onRetry, skeleton: skeleton),
      ],
    );
  }
}

/// [PagedListView] for a grid of tiles (Explore, profile grids).
class PagedGridView<T> extends StatelessWidget {
  const PagedGridView({
    required this.state,
    required this.itemBuilder,
    required this.gridDelegate,
    required this.onLoadMore,
    required this.onRetry,
    required this.skeleton,
    this.onRefresh,
    this.header,
    this.padding = EdgeInsets.zero,
    this.controller,
    super.key,
  });

  final PagedState<T> state;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;
  final SliverGridDelegate gridDelegate;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;

  /// One tile's loading layout, drawn in the grid's columns while the next
  /// page loads.
  final Widget skeleton;
  final Future<void> Function()? onRefresh;
  final Widget? header;
  final EdgeInsetsGeometry padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => AppRefreshScrollView(
    controller: controller,
    padding: padding,
    onRefresh: onRefresh,
    onNearEnd: _asks(state) ? onLoadMore : null,
    slivers: <Widget>[
      if (header != null) SliverToBoxAdapter(child: header),
      SliverGrid(
        gridDelegate: gridDelegate,
        delegate: SliverChildBuilderDelegate(
          (context, index) => itemBuilder(context, state.items[index], index),
          childCount: state.items.length,
        ),
      ),
      PagedFooter<T>(
        state: state,
        onRetry: onRetry,
        skeleton: skeleton,
        gridDelegate: gridDelegate,
      ),
    ],
  );
}

bool _asks<T>(PagedState<T> state) =>
    state.hasMore && !state.loadingMore && state.loadMoreError == null;
