import 'dart:async';

import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

/// R35 on Orders: the loading cards stand where the loaded order cards do,
/// at the same side margins and width.
class _GatedOrders extends OrderRepositoryFake {
  _GatedOrders(this.gate);

  final Completer<void> gate;

  @override
  Future<List<Order>> orders() async {
    await gate.future;
    return super.orders();
  }
}

void main() {
  testWidgets('Orders loading cards match the loaded order cards', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final gate = Completer<void>();
    await tester.pumpApp(
      const OrdersScreen(),
      reducedMotion: true,
      orderRepository: _GatedOrders(gate),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final skeleton = find.byKey(const ValueKey<String>('orders-skeleton-card'));
    expect(skeleton, findsNWidgets(3));
    final first = tester.getRect(skeleton.first);
    final second = tester.getRect(skeleton.at(1));
    gate.complete();
    await tester.pumpAndSettle();
    final loaded = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_OrderCard',
    );
    expect(loaded, findsWidgets);
    final card = tester.getRect(loaded.first);
    expect(first.left, closeTo(card.left, 1), reason: 'left');
    expect(first.width, closeTo(card.width, 1), reason: 'width');
    expect(first.top, closeTo(card.top, 1), reason: 'top');
    expect(
      second.top - first.bottom,
      closeTo(tester.getRect(loaded.at(1)).top - card.bottom, 1),
      reason: 'gap between cards',
    );
  });
}
