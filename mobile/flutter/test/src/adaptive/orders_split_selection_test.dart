import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/reduced_motion.dart';
import 'adaptive_helpers.dart';

/// The seeded customer with a designer side too: iyabo's designer orders
/// under their own ids (`d-…`, APR-9…), their activity the newest, so the
/// merged list leads with a designer-side order as APR-1087 led on the iPad.
class _BothSides extends OrderRepositoryFake {
  final OrderRepositoryFake _designer = OrderRepositoryFake(
    viewer: 'iyabo.asooke',
  );

  static const Duration _later = Duration(days: 3650);

  static Order _asDesigner(Order order) => order.copyWith(
    id: 'd-${order.id}',
    orderNumber: order.orderNumber.replaceFirst('APR-1', 'APR-9'),
    viewerRole: OrderRole.designer,
    createdAt: order.createdAt.add(_later),
    events: <OrderEvent>[
      for (final event in order.events)
        event.copyWith(createdAt: event.createdAt.add(_later)),
    ],
  );

  @override
  Future<PagedPage<Order>> ordersPage(OrderRole role, {String? cursor}) async {
    if (role == OrderRole.customer) return super.ordersPage(role);
    final page = await _designer.ordersPage(role, cursor: cursor);
    return PagedPage<Order>(
      page.items.map(_asDesigner).toList(),
      page.nextCursor,
    );
  }

  @override
  Future<Order> order(String id) async => id.startsWith('d-')
      ? _asDesigner(await _designer.order(id.substring(2)))
      : super.order(id);
}

/// N222: the order beside the iPad Orders list is always one the list shows.
void main() {
  Future<void> boot(WidgetTester tester, String location) async {
    disableTestAnimations(tester);
    useWindow(tester, const Size(1366, 1024));
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: _BothSides(),
    );
    routerOf(tester).go(location);
    await tester.pumpAndSettle();
  }

  /// The order number the detail pane heads.
  String? paneOrder(WidgetTester tester) {
    final pad = find.byType(OrderDetailPad);
    if (pad.evaluate().isEmpty) return null;
    return tester.widget<OrderDetailPad>(pad).orderId;
  }

  testWidgets('As Customer opens a customer order, As Designer a designer '
      'one, and an emptied list an empty pane', (tester) async {
    await boot(tester, const OrdersRoute().location);

    expect(find.text('As Designer'), findsOneWidget);
    final first = paneOrder(tester);
    expect(first, isNotNull);
    expect(first, isNot(startsWith('d-')), reason: 'a designer-side order');

    await tester.tap(find.text('As Designer'));
    await tester.pumpAndSettle();
    expect(paneOrder(tester), startsWith('d-'));

    // iyabo's three orders are all under way: Completed shows none.
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    expect(paneOrder(tester), isNull);
    expect(find.text('Select an order'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a routed designer-side order turns the list to its side', (
    tester,
  ) async {
    await boot(tester, const OrderDetailRoute(id: 'd-req-apr-1044').location);

    expect(paneOrder(tester), 'd-req-apr-1044');
    // The list shows the designer side: its cards name the customer.
    expect(find.text('Customer · temi.adeyemi'), findsWidgets);
    expect(find.text('Designer · maisonadaora'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
