import 'package:apparule/src/core/paging/paged_state.dart';

/// The first page and as many after it as it takes to hold [keep] items
/// (or until the last page): what a notifier's `build` returns when the list
/// is re-read behind an invalidation, so the list keeps its length and the
/// reader keeps their place. Each item is listed once, by [keyOf].
Future<PagedState<T>> readPagesUpTo<T>(
  Future<PagedPage<T>> Function(String? cursor) fetchPage,
  Object Function(T item) keyOf, {
  required int keep,
}) async {
  final items = <T>[];
  final seen = <Object>{};
  String? cursor;
  do {
    final page = await fetchPage(cursor);
    items.addAll(page.items.where((item) => seen.add(keyOf(item))));
    cursor = page.nextCursor;
  } while (cursor != null && items.length < keep);
  return PagedState<T>(items: items, nextCursor: cursor);
}
