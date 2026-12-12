/// One page as a repository returns it: its items and the opaque cursor of the
/// next page, null on the last.
class PagedPage<T> {
  const PagedPage(this.items, [this.nextCursor]);

  final List<T> items;
  final String? nextCursor;
}

/// What a paged list shows: every item loaded so far, the cursor of the next
/// page, whether one is loading, and the error of the last failed load.
class PagedState<T> {
  const PagedState({
    this.items = const [],
    this.nextCursor,
    this.loadingMore = false,
    this.loadMoreError,
  });

  final List<T> items;
  final String? nextCursor;
  final bool loadingMore;

  /// Set when the last attempt at the next page failed; the footer offers a
  /// retry and the list stops asking until it is used.
  final Object? loadMoreError;

  bool get hasMore => nextCursor != null;

  PagedState<T> copyWith({
    List<T>? items,
    Object? nextCursor = _keep,
    bool? loadingMore,
    Object? loadMoreError = _keep,
  }) => PagedState<T>(
    items: items ?? this.items,
    nextCursor: identical(nextCursor, _keep)
        ? this.nextCursor
        : nextCursor as String?,
    loadingMore: loadingMore ?? this.loadingMore,
    loadMoreError: identical(loadMoreError, _keep)
        ? this.loadMoreError
        : loadMoreError,
  );
}

const Object _keep = Object();

/// Pages of an in-memory list, for fakes: the cursor is the offset.
PagedPage<T> pageOfList<T>(List<T> all, String? cursor, {int limit = 20}) {
  final start = int.tryParse(cursor ?? '') ?? 0;
  final from = start.clamp(0, all.length);
  final end = (from + limit).clamp(0, all.length);
  return PagedPage<T>(
    all.sublist(from, end),
    end < all.length ? '$end' : null,
  );
}
