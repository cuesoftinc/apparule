import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:flutter/material.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

/// 45 orders as a customer, none as a designer, served 20 at a time.
class _Orders extends OrderRepositoryFake {
  _Orders(this.source);

  final PagedSource source;

  @override
  Future<PagedPage<Order>> ordersPage(OrderRole role, {String? cursor}) async {
    if (role == OrderRole.designer) return const PagedPage<Order>(<Order>[]);
    final seed = (await super.ordersPage(role)).items.first;
    return source.serve(<Order>[
      for (var i = 0; i < 45; i++)
        seed.copyWith(
          id: 'o$i',
          orderNumber: 'APR-${3000 + i}',
          post: seed.post.copyWith(caption: 'Look $i'),
        ),
    ], cursor);
  }
}

void main() {
  pagedListTests(
    list: 'the orders list',
    newSource: PagedSource.new,
    rowText: (i) => 'Look $i',
    open: (tester, source) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const OrdersScreen(),
        orderRepository: _Orders(source),
        reducedMotion: true,
      );
      await settle(tester);
    },
  );
}
