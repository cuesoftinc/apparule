import 'dart:collection';

import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_reload.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// C8's list ViewModel: the viewer's orders, both roles, newest first, a page
/// at a time. The API lists one role per call, so the two lists are read side
/// by side and merged by the time of their last event; a reload behind an
/// invalidation keeps as many orders on the list as were showing.
///
/// The two sides load independently: a side whose first page fails is left
/// out and named in [OrdersViewModel.failedSides] (the screen shows an
/// inline error with Retry), and the other side still lists. Only both
/// failing is the list's own error state.
final AsyncNotifierProvider<OrdersViewModel, PagedState<Order>>
ordersViewModelProvider =
    AsyncNotifierProvider.autoDispose<OrdersViewModel, PagedState<Order>>(
      OrdersViewModel.new,
    );

class OrdersViewModel extends PagedNotifier<Order> {
  _OrderMerge? _merge;

  /// Whether the viewer has orders as a designer: what shows the role
  /// switch. Known as soon as the first page is.
  bool get hasDesignerBook => _merge?.designerSeen ?? false;

  /// The sides whose first page failed to load, so the list shows only the
  /// other one. A retry is a [refresh]: it reads both sides again.
  Set<OrderRole> get failedSides =>
      _merge?.failed.keys.toSet() ?? const <OrderRole>{};

  @override
  Future<PagedState<Order>> build() => readPagesUpTo<Order>(
    fetchPage,
    keyOf,
    keep: state.value?.items.length ?? 0,
  );

  @override
  Future<PagedPage<Order>> fetchPage(String? cursor) async {
    final merge = cursor == null
        ? _merge = _OrderMerge(ref.read(orderRepositoryProvider))
        : _merge!;
    final items = await merge.next(20);
    return PagedPage<Order>(
      items,
      merge.hasMore ? '${merge.emitted}' : null,
    );
  }

  @override
  Object keyOf(Order item) => item.id;
}

DateTime _activity(Order order) =>
    order.events.isEmpty ? order.createdAt : order.events.last.createdAt;

/// The customer and designer lists read a page at a time and taken from the
/// front in the order of their last event.
class _OrderMerge {
  _OrderMerge(this._repository);

  final OrderRepository _repository;
  final Map<OrderRole, Queue<Order>> _queued = <OrderRole, Queue<Order>>{
    for (final role in OrderRole.values) role: Queue<Order>(),
  };
  final Map<OrderRole, String?> _cursor = <OrderRole, String?>{};
  final Set<OrderRole> _done = <OrderRole>{};

  /// The sides whose first page failed, with the failure.
  final Map<OrderRole, Object> failed = <OrderRole, Object>{};
  bool designerSeen = false;
  int emitted = 0;

  bool get hasMore => OrderRole.values.any(
    (role) => _queued[role]!.isNotEmpty || !_done.contains(role),
  );

  Future<void> _fill(OrderRole role) async {
    final queue = _queued[role]!;
    while (queue.isEmpty && !_done.contains(role)) {
      final first = !_cursor.containsKey(role);
      final PagedPage<Order> page;
      try {
        page = await _repository.ordersPage(role, cursor: _cursor[role]);
      } on Object catch (error) {
        // A later page failing is the list's load-more error, as before.
        if (!first) rethrow;
        failed[role] = error;
        _done.add(role);
        return;
      }
      queue.addAll(page.items);
      _cursor[role] = page.nextCursor;
      if (page.nextCursor == null) _done.add(role);
      if (first && role == OrderRole.designer && page.items.isNotEmpty) {
        designerSeen = true;
      }
    }
  }

  Future<List<Order>> next(int count) async {
    final out = <Order>[];
    while (out.length < count) {
      await Future.wait(<Future<void>>[
        for (final role in OrderRole.values) _fill(role),
      ]);
      // Neither side loaded: the list has nothing to show but the failure.
      if (failed.length == OrderRole.values.length) {
        Error.throwWithStackTrace(
          failed[OrderRole.customer]!,
          StackTrace.current,
        );
      }
      final heads = <Queue<Order>>[
        for (final queue in _queued.values)
          if (queue.isNotEmpty) queue,
      ];
      if (heads.isEmpty) break;
      final newest = heads.reduce(
        (a, b) => _activity(a.first).isBefore(_activity(b.first)) ? b : a,
      );
      out.add(newest.removeFirst());
    }
    emitted += out.length;
    return out;
  }
}
