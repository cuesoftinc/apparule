import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/presentation/shipping_widgets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/reduced_motion.dart';

const _usa = DeliveryAddress(
  recipientName: 'Temi Adeyemi',
  phone: '+14155550100',
  line1: '1 Market St',
  city: 'San Francisco',
  state: 'CA',
  postalCode: '94107',
  country: 'US',
);

const _lagos = ShippingAddress(
  name: 'Maison Adaora',
  phone: '+234 803 111 2222',
  line1: '5 Marina',
  city: 'Lagos',
  state: 'Lagos',
  postalCode: '100001',
  country: 'NG',
);

TrackingEvent _event(String key, ShipmentStatus status, String place) =>
    TrackingEvent(
      key: key,
      status: status,
      description: '',
      location: place,
      occurredAt: DateTime.utc(2026, 12, 10),
    );

OrderShipping _shipping({
  required List<TrackingEvent> events,
  required ShipmentStatus status,
}) => OrderShipping(
  international: true,
  currency: 'NGN',
  rates: const <ShippingRate>[],
  dutiesPayer: DutiesPayer.buyerAtDelivery,
  dutiesNote: '',
  status: status,
  events: events,
  customs: const <CustomsItem>[],
  carrier: 'fake',
  trackingNumber: 'FK1059',
);

void main() {
  group('TrackingTimeline', () {
    Future<void> pump(WidgetTester tester, OrderShipping shipping) =>
        tester.pumpApp(
          TrackingTimeline(shipping: shipping),
          reducedMotion: true,
        );

    testWidgets('lists the newest step first and ends on the label', (
      tester,
    ) async {
      await pump(
        tester,
        _shipping(
          status: ShipmentStatus.outForDelivery,
          events: <TrackingEvent>[
            _event('a', ShipmentStatus.inTransit, 'Lagos hub'),
            _event('b', ShipmentStatus.outForDelivery, 'San Francisco'),
          ],
        ),
      );
      final rows = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data)
          .whereType<String>()
          .toList();
      expect(rows.first, 'fake · FK1059');
      expect(
        rows.indexOf('Out for delivery · San Francisco'),
        lessThan(rows.indexOf('In transit · Lagos hub')),
      );
      expect(rows.last, anyOf('Label created', contains('Dec')));
      expect(find.text('Label created'), findsOneWidget);
      // The newest step wears the current dot, the label the done one.
      final dots = tester
          .widgetList<TimelineConnector>(find.byType(TimelineConnector))
          .map((c) => c.state)
          .toList();
      expect(dots, <TimelineDotState>[
        TimelineDotState.current,
        TimelineDotState.done,
        TimelineDotState.done,
      ]);
    });

    testWidgets('shows nothing before a label exists', (tester) async {
      await pump(
        tester,
        _shipping(status: ShipmentStatus.selected, events: const []).copyWith(
          trackingNumber: null,
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('tracking-timeline')),
        findsNothing,
      );
    });

    testWidgets('has a skeleton', (tester) async {
      await tester.pumpApp(
        const TrackingTimelineSkeleton(),
        reducedMotion: true,
      );
      expect(
        find.byKey(const ValueKey<String>('tracking-skeleton')),
        findsOneWidget,
      );
    });
  });

  group('the order detail', () {
    Future<OrderRepositoryFake> boot(
      WidgetTester tester, {
      bool address = true,
    }) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final orders = OrderRepositoryFake(shippingEnabled: true);
      await orders.saveShipFrom(_lagos);
      if (address) await orders.updateDelivery('req-apr-1033', _usa);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
      );
      routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1033').location);
      await tester.pumpAndSettle();
      return orders;
    }

    testWidgets('quotes shipping, shows the duties note, totals the choice', (
      tester,
    ) async {
      await boot(tester);
      expect(find.text('Shipping'), findsWidgets);
      expect(find.text('Express'), findsOneWidget);
      expect(find.text('Standard'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('duties-note')),
        findsOneWidget,
      );
      expect(find.text('Choose a shipping option to pay.'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('shipping-total')),
        findsNothing,
      );

      await tester.tap(find.text('Standard'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('shipping-total')),
        findsOneWidget,
      );
      expect(find.text('Choose a shipping option to pay.'), findsNothing);
    });

    testWidgets('an address a country rejects offers to fix it', (
      tester,
    ) async {
      await boot(tester, address: false);
      expect(
        find.byKey(const ValueKey<String>('shipping-address-problem')),
        findsOneWidget,
      );
      expect(find.text('Edit Address'), findsOneWidget);
    });

    testWidgets('no pickup address says so', (tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final orders = OrderRepositoryFake(shippingEnabled: true);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
      );
      routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1033').location);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('shipping-pickup-missing')),
        findsOneWidget,
      );
    });

    testWidgets('a deployment with no carrier shows no shipping section', (
      tester,
    ) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: OrderRepositoryFake(),
      );
      routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1033').location);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('shipping-section')),
        findsNothing,
      );
    });
  });

  group('the designer edits the parcel and the customs', () {
    Future<OrderRepositoryFake> bootDesigner(WidgetTester tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final orders = OrderRepositoryFake(shippingEnabled: true)
        ..viewer = 'maisonadaora';
      await orders.saveShipFrom(_lagos);
      orders.viewer = 'temi.adeyemi';
      await orders.updateDelivery('req-apr-1033', _usa);
      await orders.quoteShipping('req-apr-1033');
      orders.viewer = 'maisonadaora';
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
      );
      routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1033').location);
      await tester.pumpAndSettle();
      return orders;
    }

    testWidgets('the parcel sheet shows each field with its help and saves', (
      tester,
    ) async {
      final orders = await bootDesigner(tester);
      await tester.tap(find.byKey(const ValueKey<String>('edit-parcel')));
      await tester.pumpAndSettle();
      expect(find.text('Packed, between 50 and 30 000 grams.'), findsOneWidget);
      expect(find.text('Longest side, 1 to 120 centimetres.'), findsOneWidget);

      final weight = find
          .descendant(
            of: find.byType(Sheet),
            matching: find.byType(EditableText),
          )
          .first;
      await tester.enterText(weight, '10');
      await tester.tap(find.text('Save Parcel'));
      await tester.pumpAndSettle();
      expect(find.text('Between 50 g and 30 kg'), findsOneWidget);

      await tester.enterText(weight, '1200');
      await tester.tap(find.text('Save Parcel'));
      await tester.pumpAndSettle();
      expect(find.text('Save Parcel'), findsNothing);
      final saved = await orders.order('req-apr-1033');
      expect(saved.shipping!.parcel!.weightG, 1200);
    });

    testWidgets(
      'the customs sheet has an HS picker and keeps a corrected line',
      (
        tester,
      ) async {
        final orders = await bootDesigner(tester);
        await tester.tap(find.byKey(const ValueKey<String>('edit-customs')));
        await tester.pumpAndSettle();
        expect(find.text('Pick an HS code'), findsOneWidget);
        expect(find.textContaining('Six, eight or ten digits'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey<String>('hs-picker-0')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('620442').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save Customs'));
        await tester.pumpAndSettle();
        final saved = await orders.order('req-apr-1033');
        expect(saved.shipping!.customs.single.hsCode, '620442');
      },
    );

    testWidgets('the shopper gets no editor', (tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final orders = OrderRepositoryFake(shippingEnabled: true)
        ..viewer = 'maisonadaora';
      await orders.saveShipFrom(_lagos);
      orders.viewer = 'temi.adeyemi';
      await orders.updateDelivery('req-apr-1033', _usa);
      await orders.quoteShipping('req-apr-1033');
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
      );
      routerOf(tester).go(const OrderDetailRoute(id: 'req-apr-1033').location);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('edit-parcel')), findsNothing);
    });
  });

  testWidgets(
    'a delivered-by-carrier order shows its tracking and the held payment',
    (tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      const id = 'req-apr-1033';
      final orders = OrderRepositoryFake(shippingEnabled: true)
        ..viewer = 'maisonadaora';
      await orders.saveShipFrom(_lagos);
      orders.viewer = 'temi.adeyemi';
      await orders.updateDelivery(id, _usa);
      final quoted = await orders.quoteShipping(id);
      await orders.selectShipping(id, quoted.shipping!.rates.last.id);
      await orders.pay(id);
      orders.viewer = 'maisonadaora';
      await orders.startProgress(id);
      await orders.ship(id);
      for (var i = 0; i < 4; i++) {
        await orders.advanceTracking(id);
      }
      orders.viewer = 'temi.adeyemi';
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
      );
      routerOf(tester).go(const OrderDetailRoute(id: id).location);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tracking-timeline')),
        findsOneWidget,
      );
      expect(find.text('Delivered · Destination city'), findsOneWidget);
      expect(
        find.text('Your payment is held until you receive your order'),
        findsOneWidget,
      );
    },
  );
}
