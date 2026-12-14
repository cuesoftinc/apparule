import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/request_pad.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/reduced_motion.dart';

/// N222: the order header names the order, each order state badge draws its
/// own glyph, and the order open beside the iPad list is one the list shows.
void main() {
  /// The campaign kinds' glyphs: they mean campaign states, never an order's.
  final campaignGlyphs = <IconData>{
    AppIcons.play,
    AppIcons.pause,
    AppIcons.calendar,
  };

  group('order state glyphs', () {
    test('every order state maps to its intended glyph', () {
      const intended = <OrderStatus, IconData>{
        OrderStatus.requested: AppIcons.mail,
        OrderStatus.quoted: AppIcons.receipt,
        OrderStatus.paid: AppIcons.shieldCheck,
        OrderStatus.inProgress: AppIcons.scissors,
        OrderStatus.shipped: AppIcons.send,
        OrderStatus.delivered: AppIcons.circleCheck,
        OrderStatus.refunded: AppIcons.undo,
        OrderStatus.declined: AppIcons.block,
        OrderStatus.disputed: AppIcons.flag,
        OrderStatus.cancelled: AppIcons.close,
      };
      expect(intended.keys, unorderedEquals(OrderStatus.values));
      for (final status in OrderStatus.values) {
        expect(orderStatusIcon(status), intended[status], reason: '$status');
      }
      final glyphs = OrderStatus.values.map(orderStatusIcon).toSet();
      expect(glyphs, hasLength(OrderStatus.values.length));
      expect(glyphs.intersection(campaignGlyphs), isEmpty);
    });

    test('wholesale, sample and freshness states never borrow a campaign '
        'glyph', () {
      final glyphs = <IconData>{
        ...OrderState.values.map(orderStateIcon),
        ...SampleState.values.map(sampleStateIcon),
        for (final value in <StatusPillValue>[
          StatusPillValue.fresh,
          StatusPillValue.aging,
          StatusPillValue.stale,
        ])
          freshnessIconOf(value),
      };
      expect(glyphs.intersection(campaignGlyphs), isEmpty);
      expect(orderStateIcon(OrderState.accepted), AppIcons.circleCheck);
      expect(sampleStateIcon(SampleState.approved), AppIcons.circleCheck);
      expect(freshnessIconOf(StatusPillValue.fresh), AppIcons.circleCheck);
    });

    testWidgets('the badge draws the state glyph, not the tone kind glyph', (
      tester,
    ) async {
      await tester.pumpApp(
        const OrderStatusBadge(status: OrderStatus.delivered),
      );
      expect(find.byIcon(AppIcons.circleCheck), findsOneWidget);
      expect(find.byIcon(AppIcons.play), findsNothing);
      expect(find.text('Delivered'), findsOneWidget);
    });
  });

  testWidgets('the phone order header is the order number, not the caption', (
    tester,
  ) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: OrderRepositoryFake(),
    );
    routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1042').location);
    await tester.pumpAndSettle();

    final header = find.byType(AppHeader);
    expect(
      find.descendant(of: header, matching: find.text('Order APR-1042')),
      findsOneWidget,
    );
  });

  group('the order open beside the list', () {
    late List<Order> customer;
    late List<Order> designer;
    late List<Order> merged;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final repository = OrderRepositoryFake();
      customer = (await repository.ordersPage(OrderRole.customer)).items;
      // A designer-side order with the newest activity: the merged list
      // leads with it, as APR-1087 led on the iPad (N222).
      designer = <Order>[
        customer.first.copyWith(
          id: 'req-designer',
          orderNumber: 'APR-1087',
          viewerRole: OrderRole.designer,
          status: OrderStatus.cancelled,
          createdAt: DateTime(2100),
          events: const <OrderEvent>[],
        ),
      ];
      merged = <Order>[...designer, ...customer];
    });

    List<Order> shown(
      OrderRole role, [
      OrdersFilter filter = OrdersFilter.all,
    ]) => visibleOrders(
      merged,
      hasDesignerSide: true,
      role: role,
      filter: filter,
    );

    test('with nothing chosen it is the first order the list shows', () {
      final visible = shown(OrderRole.customer);
      expect(merged.first.viewerRole, OrderRole.designer);
      expect(
        openOrderOf(
          selected: null,
          openId: null,
          loaded: merged,
          visible: visible,
        ),
        visible.first.id,
      );
      expect(visible.first.viewerRole, OrderRole.customer);
    });

    test('a chosen order the side or filter hides gives way', () {
      expect(
        openOrderOf(
          selected: 'req-designer',
          openId: null,
          loaded: merged,
          visible: shown(OrderRole.customer),
        ),
        shown(OrderRole.customer).first.id,
      );
      final active = shown(OrderRole.designer, OrdersFilter.active);
      expect(active, isEmpty);
      expect(
        openOrderOf(
          selected: 'req-designer',
          openId: 'req-designer',
          loaded: merged,
          visible: active,
        ),
        isNull,
      );
    });

    test('a chosen order the list shows stays open', () {
      final visible = shown(OrderRole.customer);
      expect(
        openOrderOf(
          selected: visible.last.id,
          openId: null,
          loaded: merged,
          visible: visible,
        ),
        visible.last.id,
      );
    });

    test('a routed order the loaded pages do not hold yet stays open', () {
      expect(
        openOrderOf(
          selected: 'req-on-page-two',
          openId: 'req-on-page-two',
          loaded: merged,
          visible: shown(OrderRole.customer),
        ),
        'req-on-page-two',
      );
      // A stale choice from another session does not.
      expect(
        openOrderOf(
          selected: 'req-gone',
          openId: null,
          loaded: merged,
          visible: shown(OrderRole.customer),
        ),
        shown(OrderRole.customer).first.id,
      );
    });
  });
}
