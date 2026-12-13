import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// A page's content that pages: [slivers] (the chips, cards, rows or tiles the
/// page draws, built from the items loaded so far) in the platform's pull to
/// refresh, the next page asked for one screen before the end, the footer
/// under the last one.
///
/// The near-end ask is always handed over ([PagedNotifier.loadMore] ignores
/// it while a page loads, after the last and while a failed one waits):
/// [AppRefreshScrollView] changes its widget tree when the ask goes null, and
/// that would drop the scroll position each time a page starts loading. The
/// ask is made after the frame: a scroll can report its size while the tree
/// builds, and a provider may not change then.
class PagedSliversView<T> extends StatelessWidget {
  const PagedSliversView({
    required this.state,
    required this.notifier,
    required this.slivers,
    required this.skeleton,
    this.onRefresh,
    this.padding = const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    this.screenInsets = true,
    this.systemPadding = false,
    super.key,
  });

  final PagedState<T> state;
  final PagedNotifier<T> notifier;
  final List<Widget> slivers;

  /// The loaded rows' own loading layout, drawn under the last one while the
  /// next page loads.
  final Widget skeleton;

  /// What a pull re-reads when it is more than the list itself.
  final Future<void> Function()? onRefresh;
  final EdgeInsetsGeometry padding;
  final bool screenInsets;
  final bool systemPadding;

  @override
  Widget build(BuildContext context) => AppRefreshScrollView(
    padding: padding,
    screenInsets: screenInsets,
    systemPadding: systemPadding,
    onRefresh: onRefresh ?? notifier.refresh,
    onNearEnd: () => unawaited(Future<void>.microtask(notifier.loadMore)),
    slivers: <Widget>[
      ...slivers,
      PagedFooter<T>(
        state: state,
        onRetry: notifier.retry,
        skeleton: skeleton,
      ),
    ],
  );
}

/// [PagedSliversView] over [children] laid out as one list.
class PagedChildrenView<T> extends StatelessWidget {
  const PagedChildrenView({
    required this.state,
    required this.notifier,
    required this.children,
    required this.skeleton,
    this.onRefresh,
    this.padding = const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    this.screenInsets = true,
    this.systemPadding = false,
    super.key,
  });

  final PagedState<T> state;
  final PagedNotifier<T> notifier;
  final List<Widget> children;
  final Widget skeleton;
  final Future<void> Function()? onRefresh;
  final EdgeInsetsGeometry padding;
  final bool screenInsets;
  final bool systemPadding;

  @override
  Widget build(BuildContext context) => PagedSliversView<T>(
    state: state,
    notifier: notifier,
    skeleton: skeleton,
    onRefresh: onRefresh,
    padding: padding,
    screenInsets: screenInsets,
    systemPadding: systemPadding,
    slivers: <Widget>[
      SliverList(delegate: SliverChildListDelegate(children)),
    ],
  );
}

/// What stands where a filter shows nothing of the pages loaded so far while
/// more pages exist: the next page is asked for until a row matches or the
/// pages end, with [skeleton] meanwhile and Try Again when one fails.
class PagedFillMore<T> extends StatelessWidget {
  const PagedFillMore({
    required this.state,
    required this.notifier,
    required this.skeleton,
    super.key,
  });

  final PagedState<T> state;
  final PagedNotifier<T> notifier;
  final Widget skeleton;

  @override
  Widget build(BuildContext context) {
    if (state.hasMore && !state.loadingMore && state.loadMoreError == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => notifier.loadMore());
    }
    if (state.loadMoreError == null) return skeleton;
    return Center(
      child: Button(
        label: context.l10n.homeTryAgain,
        kind: ButtonKind.secondary,
        size: ButtonSize.sm,
        onPressed: notifier.retry,
      ),
    );
  }
}
