import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:material_ui/material_ui.dart';

/// A paged list laid out at its own height inside a page or sheet that
/// scrolls: the rows do not scroll on their own, and the next page is asked
/// for when the page around them is within one screen of its end.
class EmbeddedPagedList<T> extends StatelessWidget {
  const EmbeddedPagedList({
    required this.state,
    required this.itemBuilder,
    required this.onLoadMore,
    required this.onRetry,
    this.skeleton = const SizedBox.shrink(),
    super.key,
  });

  final PagedState<T> state;
  final Widget Function(BuildContext context, T item) itemBuilder;
  final VoidCallback onLoadMore;
  final VoidCallback onRetry;
  final Widget skeleton;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      CustomScrollView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverList.builder(
            itemCount: state.items.length,
            itemBuilder: (context, index) =>
                itemBuilder(context, state.items[index]),
          ),
          PagedFooter<T>(state: state, onRetry: onRetry, skeleton: skeleton),
        ],
      ),
      _AncestorNearEnd(
        onNearEnd:
            state.hasMore && !state.loadingMore && state.loadMoreError == null
            ? onLoadMore
            : null,
      ),
    ],
  );
}

/// Asks for the next page while the scroll view it sits in is within one
/// screen of its end; it draws nothing.
class _AncestorNearEnd extends StatefulWidget {
  const _AncestorNearEnd({required this.onNearEnd});

  final VoidCallback? onNearEnd;

  @override
  State<_AncestorNearEnd> createState() => _AncestorNearEndState();
}

class _AncestorNearEndState extends State<_AncestorNearEnd> {
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = Scrollable.maybeOf(context)?.position;
    if (next != _position) {
      _position?.removeListener(_check);
      _position = next?..addListener(_check);
    }
    _checkAfterFrame();
  }

  @override
  void didUpdateWidget(_AncestorNearEnd oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkAfterFrame();
  }

  @override
  void dispose() {
    _position?.removeListener(_check);
    super.dispose();
  }

  void _checkAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());

  void _check() {
    final position = _position;
    if (!mounted || position == null || !position.hasContentDimensions) return;
    if (nearEnd(position)) widget.onNearEnd?.call();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
