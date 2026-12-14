import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:riverpod/riverpod.dart';

/// The one paging pattern: the first page on build, [loadMore] appends the
/// next, [retry] repeats a failed one, [refresh] re-reads page one in place.
///
/// - The first page failing is the provider's own error state.
/// - A later page failing keeps every loaded item and sets
///   [PagedState.loadMoreError]; nothing is lost.
/// - [refresh] keeps the old list on screen until the new first page lands,
///   and replaces it in one step (the scroll position stays); a load of an
///   older generation that lands afterwards is dropped.
/// - [keyOf] de-duplicates across pages; [mutate] is how optimistic local
///   changes edit the loaded items, and [reconcile] decides what a refresh
///   keeps of them.
abstract class PagedNotifier<T> extends AsyncNotifier<PagedState<T>> {
  /// Reads the page that [cursor] opens (null: the first).
  Future<PagedPage<T>> fetchPage(String? cursor);

  /// The identity of an item, so a page that repeats one never lists it twice.
  Object keyOf(T item);

  /// What a refresh shows from [fresh] (the new first page) given the items
  /// [current] on screen. The default is the fresh page; override to carry
  /// local, not yet confirmed items over.
  List<T> reconcile(List<T> fresh, List<T> current) => fresh;

  int _generation = 0;
  int _refreshes = 0;

  @override
  Future<PagedState<T>> build() async {
    final page = await fetchPage(null);
    return PagedState<T>(
      items: _unique(page.items, const []),
      nextCursor: page.nextCursor,
    );
  }

  /// Appends the next page; a no-op while one loads, after the last, and
  /// while a failed one waits for [retry].
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        !current.hasMore ||
        current.loadingMore ||
        current.loadMoreError != null) {
      return;
    }
    await _loadNext(current);
  }

  /// Tries the page that failed again.
  Future<void> retry() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    await _loadNext(current.copyWith(loadMoreError: null));
  }

  Future<void> _loadNext(PagedState<T> from) async {
    final generation = _generation;
    state = AsyncData(from.copyWith(loadingMore: true, loadMoreError: null));
    try {
      final page = await fetchPage(from.nextCursor);
      if (generation != _generation || !ref.mounted) return;
      final latest = state.value ?? from;
      state = AsyncData(
        latest.copyWith(
          items: [...latest.items, ..._unique(page.items, latest.items)],
          nextCursor: page.nextCursor,
          loadingMore: false,
        ),
      );
    } on Object catch (error) {
      if (generation != _generation || !ref.mounted) return;
      state = AsyncData(
        (state.value ?? from).copyWith(
          loadingMore: false,
          loadMoreError: error,
        ),
      );
    }
  }

  /// Pull to refresh: back to the first page, the old list shown meanwhile.
  /// A failed refresh throws and leaves the list as it was.
  Future<void> refresh() async {
    final current = state.value;
    if (current == null) {
      ref.invalidateSelf();
      await future;
      return;
    }
    final mine = ++_refreshes;
    final page = await fetchPage(null);
    if (mine != _refreshes || !ref.mounted) return;
    _generation++;
    final latest = state.value ?? current;
    state = AsyncData(
      PagedState<T>(
        items: _unique(reconcile(page.items, latest.items), const []),
        nextCursor: page.nextCursor,
      ),
    );
  }

  /// Edits the loaded items in place (an optimistic change); the cursor stays.
  void mutate(List<T> Function(List<T> items) change) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(items: change(current.items)));
  }

  List<T> _unique(List<T> page, List<T> seen) {
    final keys = <Object>{for (final item in seen) keyOf(item)};
    return <T>[
      for (final item in page)
        if (keys.add(keyOf(item))) item,
    ];
  }
}
