import 'dart:async';

import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 45 ids in pages of 20, with switches for the failures and the refresh data.
class _Source {
  List<int> all = List<int>.generate(45, (i) => i);
  int failFetches = 0;
  int fetches = 0;
  Completer<void>? hold;

  Future<PagedPage<int>> fetch(String? cursor) async {
    fetches++;
    if (hold != null) await hold!.future;
    if (failFetches > 0) {
      failFetches--;
      throw StateError('offline');
    }
    return pageOfList(all, cursor);
  }
}

class _Ids extends PagedNotifier<int> {
  _Ids(this.source);

  final _Source source;

  @override
  Future<PagedPage<int>> fetchPage(String? cursor) => source.fetch(cursor);

  @override
  Object keyOf(int item) => item;
}

void main() {
  familyTests();
  late _Source source;
  late ProviderContainer container;
  late AsyncNotifierProvider<_Ids, PagedState<int>> provider;

  setUp(() {
    source = _Source();
    provider = AsyncNotifierProvider<_Ids, PagedState<int>>(
      () => _Ids(source),
    );
    container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(provider, (_, _) {});
  });

  PagedState<int> now() => container.read(provider).requireValue;
  _Ids notifier() => container.read(provider.notifier);

  test(
    'opens on the first page and walks to the end without a repeat',
    () async {
      await container.read(provider.future);
      expect(now().items, List<int>.generate(20, (i) => i));
      expect(now().hasMore, isTrue);

      await notifier().loadMore();
      await notifier().loadMore();
      expect(now().items, List<int>.generate(45, (i) => i));
      expect(now().hasMore, isFalse);

      final before = source.fetches;
      await notifier().loadMore();
      expect(
        source.fetches,
        before,
        reason: 'nothing asked after the last page',
      );
    },
  );

  test('a second loadMore while one is in flight asks once', () async {
    await container.read(provider.future);
    source.hold = Completer<void>();
    final first = notifier().loadMore();
    final second = notifier().loadMore();
    expect(now().loadingMore, isTrue);
    source.hold!.complete();
    await Future.wait([first, second]);
    expect(source.fetches, 2);
    expect(now().items, hasLength(40));
  });

  test(
    'a failed page keeps the list, waits for retry, then continues',
    () async {
      await container.read(provider.future);
      source.failFetches = 1;
      await notifier().loadMore();
      expect(now().items, hasLength(20));
      expect(now().loadMoreError, isNotNull);
      expect(now().loadingMore, isFalse);

      final asked = source.fetches;
      await notifier().loadMore();
      expect(source.fetches, asked, reason: 'a failed page is not hammered');

      await notifier().retry();
      expect(now().loadMoreError, isNull);
      expect(now().items, hasLength(40));
    },
  );

  test('a first page that fails is the provider error', () async {
    final failing = _Source()..failFetches = 1;
    final other = AsyncNotifierProvider<_Ids, PagedState<int>>(
      () => _Ids(failing),
    );
    container.listen(other, (_, _) {});
    await expectLater(container.read(other.future), throwsStateError);
    expect(container.read(other).hasError, isTrue);
  });

  test('refresh keeps the list until the new first page replaces it', () async {
    await container.read(provider.future);
    await notifier().loadMore();
    expect(now().items, hasLength(40));

    source
      ..all = <int>[100, ...source.all]
      ..hold = Completer<void>();
    final refreshing = notifier().refresh();
    expect(now().items, hasLength(40), reason: 'old list stays while reading');
    source.hold!.complete();
    await refreshing;

    expect(now().items.first, 100);
    expect(now().items, hasLength(20));
    expect(now().hasMore, isTrue);
  });

  test('a page that lands after a refresh is dropped', () async {
    await container.read(provider.future);
    final gate = source.hold = Completer<void>();
    final late = notifier().loadMore();
    source
      ..hold = null
      ..all = <int>[100, ...source.all];
    await notifier().refresh();
    expect(now().items.first, 100);
    gate.complete();
    await late;
    expect(now().items.toSet(), hasLength(now().items.length));
    expect(now().items, hasLength(20));
    expect(now().loadingMore, isFalse);
  });

  test('a failed refresh leaves the list as it was', () async {
    await container.read(provider.future);
    source.failFetches = 1;
    await expectLater(notifier().refresh(), throwsStateError);
    expect(now().items, hasLength(20));
  });

  test('a repeated item across pages is listed once', () async {
    await container.read(provider.future);
    source.all = <int>[19, ...source.all];
    await notifier().loadMore();
    expect(now().items.where((i) => i == 19), hasLength(1));
  });

  test('mutate edits the loaded items and keeps the cursor', () async {
    await container.read(provider.future);
    final cursor = now().nextCursor;
    notifier().mutate((items) => items.where((i) => i != 3).toList());
    expect(now().items, isNot(contains(3)));
    expect(now().nextCursor, cursor);
  });
}

class _FamilyIds extends PagedNotifier<int> {
  _FamilyIds(this.owner);

  final String owner;

  @override
  Future<PagedPage<int>> fetchPage(String? cursor) async =>
      pageOfList(List<int>.generate(30, (i) => i), cursor);

  @override
  Object keyOf(int item) => item;
}

/// How a screen declares a paged list per argument.
// ignore: specify_nonobvious_property_types
final _familyIdsProvider = AsyncNotifierProvider.autoDispose
    .family<_FamilyIds, PagedState<int>, String>(_FamilyIds.new);

void familyTests() {
  test(
    'a family of paged lists is declared with the notifier constructor',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen(_familyIdsProvider('ada'), (_, _) {});
      final first = await container.read(_familyIdsProvider('ada').future);
      expect(first.items, hasLength(20));
      expect(container.read(_familyIdsProvider('ada').notifier).owner, 'ada');
    },
  );
}
