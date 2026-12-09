import 'dart:convert';

import 'package:apparule/src/features/orders/data/order_repository_api.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/order_exception.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/stub_dio.dart';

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

Map<String, dynamic> _orderJson({Map<String, dynamic>? shipping}) => {
  'id': 'r-1',
  'order_number': 'APR-1042',
  'status': 'shipped',
  'created_at': '2026-12-01T10:00:00Z',
  'quote_cents': 7000000,
  'currency': 'NGN',
  'post': {'id': 'p-1', 'caption': 'Agbada set', 'thumb_url': ''},
  'customer': {'id': 'u-customer', 'username': 'temi'},
  'designer': {'id': 'u-designer', 'username': 'maisonadaora'},
  'snapshot': {
    'values': {'measurements': <Object>[]},
  },
  'events': <Object>[],
  'payment': {
    'state': 'held',
    'amount_cents': 7800000,
    'platform_fee_cents': 700000,
    'shipping_cents': 860000,
    'insurance_cents': 60000,
  },
  'shipping': ?shipping,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  shippingEditTests();
  insuranceTests();

  group('the API order carries its shipping', () {
    test('rates, customs, duties and the tracking timeline map across', () {
      final order = orderFromJson(
        _orderJson(
          shipping: {
            'international': true,
            'currency': 'NGN',
            'duties_payer': 'buyer_at_delivery',
            'duties_note': 'Import duties are not in this price.',
            'carrier': 'fake',
            'tracking_number': 'FK1',
            'status': 'in_transit',
            'parcel': {
              'garment_type': 'agbada',
              'weight_g': 1700,
              'length_cm': 50,
              'width_cm': 40,
              'height_cm': 12,
            },
            'customs': [
              {
                'description': 'Agbada set',
                'hs_code': '621139',
                'origin_country': 'NG',
                'quantity': 1,
                'declared_cents': 7000000,
              },
            ],
            'rates': [
              {
                'id': 'r1',
                'carrier': 'fake',
                'service': 'Standard',
                'amount_cents': 800000,
                'insurance_cents': 60000,
                'insured_cents': 4000000,
                'currency': 'NGN',
                'eta_min_days': 3,
                'eta_max_days': 7,
                'duties_included': false,
                'expires_at': '2026-12-10T10:00:00Z',
              },
            ],
            'selected': {
              'id': 'r1',
              'carrier': 'fake',
              'service': 'Standard',
              'amount_cents': 800000,
              'currency': 'NGN',
              'expires_at': '2026-12-10T10:00:00Z',
            },
            'events': [
              {
                'key': 'e1',
                'status': 'in_transit',
                'description': 'Left Lagos',
                'location': 'Lagos',
                'occurred_at': '2026-12-02T08:00:00Z',
              },
            ],
          },
        ),
        OrderRole.customer,
      );
      final shipping = order.shipping!;
      expect(shipping.dutiesPayer, DutiesPayer.buyerAtDelivery);
      expect(shipping.selected?.amountCents, 800000);
      expect(shipping.rates.single.etaMaxDays, 7);
      expect(shipping.rates.single.insuranceCents, 60000);
      expect(shipping.rates.single.insuredCents, 4000000);
      expect(shipping.rates.single.totalCents, 860000);
      expect(shipping.customs.single.hsCode, '621139');
      expect(shipping.parcel?.weightG, 1700);
      expect(shipping.trackingNumber, 'FK1');
      expect(shipping.events.single.status, ShipmentStatus.inTransit);
      expect(order.payment?.shippingCents, 860000);
      expect(order.payment?.insuranceCents, 60000);
    });

    test('an order with no shipping reads as none', () {
      expect(orderFromJson(_orderJson(), OrderRole.customer).shipping, isNull);
    });
  });

  group('the API says why shipping was refused', () {
    late Dio dio;

    OrderRepositoryApi reply(int status, Object body) {
      dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'))
        ..httpClientAdapter = StubAdapter((options, _) {
          if (options.path == '/api/v1/me') {
            return stubJson(200, {'id': 'u-customer'});
          }
          return stubJson(status, body);
        });
      return OrderRepositoryApi(dio: dio);
    }

    Future<OrderException> refused(Future<Object?> call) async {
      try {
        await call;
      } on OrderException catch (error) {
        return error;
      }
      fail('expected an OrderException');
    }

    test('no carrier, no pickup address, a bad address, no rates', () async {
      Map<String, Object?> err(String code, [Object? details]) => {
        'error': {'code': code, 'message': code, 'details': ?details},
      };
      final off = await refused(
        reply(404, err('shipping_unavailable')).quoteShipping('r-1'),
      );
      expect(off.code, OrderErrorCode.shippingUnavailable);
      final pickup = await refused(
        reply(409, err('ship_from_missing')).quoteShipping('r-1'),
      );
      expect(pickup.code, OrderErrorCode.shipFromMissing);
      final address = await refused(
        reply(
          422,
          err('address_invalid', {
            'fields': [
              {'field': 'postal_code', 'message': 'Required'},
            ],
          }),
        ).quoteShipping('r-1'),
      );
      expect(address.code, OrderErrorCode.addressInvalid);
      expect(address.fields, {'postal_code': 'Required'});
      final none = await refused(
        reply(422, err('no_rates')).quoteShipping('r-1'),
      );
      expect(none.code, OrderErrorCode.shippingFailed);
    });

    test('selecting a rate and the pickup address use their routes', () async {
      final repo = reply(200, _orderJson());
      await repo.selectShipping('r-1', 'rate-7');
      final selected = (dio.httpClientAdapter as StubAdapter).requests
          .lastWhere(
            (r) => r.options.path != '/api/v1/me',
          );
      expect(selected.options.path, '/api/v1/requests/r-1/shipping/select');
      expect(jsonDecode(selected.body), {'rate_id': 'rate-7'});

      final saver = reply(200, {
        'ship_from': {
          'name': 'Maison Adaora',
          'phone': '+234 803 111 2222',
          'line1': '5 Marina',
          'city': 'Lagos',
          'state': 'Lagos',
          'postal_code': '100001',
          'country': 'NG',
        },
      });
      final saved = await saver.saveShipFrom(_lagos);
      expect(saved.postalCode, '100001');
      final put = (dio.httpClientAdapter as StubAdapter).requests.lastWhere(
        (r) => r.options.path != '/api/v1/me',
      );
      expect(put.options.method, 'PUT');
      expect(put.options.path, '/api/v1/me/ship-from');
      expect((await saver.shipFrom())?.country, 'NG');
    });
  });

  group('the fake carrier walks an order from quote to delivered', () {
    OrderRepositoryFake fake() => OrderRepositoryFake(
      now: () => DateTime.utc(2026, 12, 9, 12),
      shippingEnabled: true,
    );

    Future<T> asCustomer<T>(OrderRepositoryFake f, Future<T> Function() run) {
      f.viewer = 'temi.adeyemi';
      return run();
    }

    Future<T> asDesigner<T>(OrderRepositoryFake f, Future<T> Function() run) {
      f.viewer = 'maisonadaora';
      return run();
    }

    test('off by default: quoting answers shippingUnavailable', () async {
      final f = OrderRepositoryFake();
      await expectLater(
        f.quoteShipping('req-apr-1033'),
        throwsA(
          isA<OrderException>().having(
            (e) => e.code,
            'code',
            OrderErrorCode.shippingUnavailable,
          ),
        ),
      );
    });

    test('quote, choose, pay quote plus shipping, label, deliver', () async {
      final f = fake();
      const id = 'req-apr-1033'; // quoted, 4 000 000 kobo
      await expectLater(
        asCustomer(f, () => f.quoteShipping(id)),
        throwsA(
          isA<OrderException>().having(
            (e) => e.code,
            'code',
            OrderErrorCode.shipFromMissing,
          ),
        ),
      );
      await expectLater(
        asDesigner(f, () => f.saveShipFrom(_lagos.copyWith(postalCode: '12'))),
        throwsA(
          isA<OrderException>().having(
            (e) => e.fields.keys,
            'fields',
            contains('postal_code'),
          ),
        ),
      );
      await asDesigner(f, () => f.saveShipFrom(_lagos));

      // The seeded address has no postcode: a country that needs one refuses.
      await expectLater(
        asCustomer(f, () => f.quoteShipping(id)),
        throwsA(
          isA<OrderException>().having(
            (e) => e.fields.keys,
            'fields',
            contains('postal_code'),
          ),
        ),
      );
      await asCustomer(f, () => f.updateDelivery(id, _usa));
      final quoted = await asCustomer(f, () => f.quoteShipping(id));
      final shipping = quoted.shipping!;
      expect(shipping.international, isTrue);
      expect(shipping.dutiesPayer, DutiesPayer.buyerAtDelivery);
      expect(shipping.dutiesNote, contains('not in this price'));
      expect(shipping.customs.single.declaredCents, 4000000);

      await expectLater(
        asCustomer(f, () => f.pay(id)),
        throwsA(isA<StateError>()),
      );
      final rate = shipping.rates.last;
      await asCustomer(f, () => f.selectShipping(id, rate.id));
      final paid = await asCustomer(f, () => f.pay(id));
      // The carrier's rate plus its insurance at the declared value (R57, R58).
      expect(rate.insuredCents, 4000000);
      expect(rate.insuranceCents, 4000000 * 15 ~/ 1000);
      expect(paid.payment!.amountCents, 4000000 + rate.totalCents);
      expect(paid.payment!.shippingCents, rate.totalCents);
      expect(paid.payment!.insuranceCents, rate.insuranceCents);
      expect(paid.payment!.platformFeeCents, 400000);

      await asDesigner(f, () => f.startProgress(id));
      final shipped = await asDesigner(f, () => f.ship(id));
      expect(shipped.tracking, startsWith('FK'));
      expect(shipped.shipping!.status, ShipmentStatus.labelCreated);

      for (var i = 0; i < 3; i++) {
        await f.advanceTracking(id);
      }
      expect(
        (await asCustomer(f, () => f.order(id))).status,
        OrderStatus.shipped,
      );
      final done = await f.advanceTracking(id);
      // The carrier's delivery starts the auto-release clock; the payment stays held.
      expect(done.status, OrderStatus.shipped);
      expect(done.payment!.state, PaymentState.held);
      expect(done.autoReleaseAt, DateTime.utc(2026, 12, 23, 12));
      expect(done.shipping!.events, hasLength(4));
      final confirmed = await asCustomer(f, () => f.confirmDelivery(id));
      expect(confirmed.status, OrderStatus.delivered);
      expect(confirmed.payment!.state, PaymentState.released);
    });

    test('a new address drops the quote', () async {
      final f = fake();
      await asDesigner(f, () => f.saveShipFrom(_lagos));
      await asCustomer(f, () => f.updateDelivery('req-apr-1033', _usa));
      final quoted = await asCustomer(f, () => f.quoteShipping('req-apr-1033'));
      expect(quoted.shipping, isNotNull);
      final moved = await asCustomer(
        f,
        () => f.updateDelivery(
          'req-apr-1033',
          _usa.copyWith(postalCode: '94108'),
        ),
      );
      expect(moved.shipping, isNull);
    });
  });
}

void shippingEditTests() {
  group('the designer corrects the parcel and the customs lines', () {
    OrderRepositoryFake fake() => OrderRepositoryFake(
      now: () => DateTime.utc(2026, 12, 9, 12),
      shippingEnabled: true,
    );

    Future<OrderRepositoryFake> quoted() async {
      final f = fake();
      f.viewer = 'maisonadaora';
      await f.saveShipFrom(_lagos);
      f.viewer = 'temi.adeyemi';
      await f.updateDelivery('req-apr-1033', _usa);
      await f.quoteShipping('req-apr-1033');
      f.viewer = 'maisonadaora';
      return f;
    }

    Matcher refusing(OrderErrorCode code, List<String> fields) => throwsA(
      isA<OrderException>()
          .having((e) => e.code, 'code', code)
          .having((e) => e.fields.keys.toList(), 'fields', fields),
    );

    test(
      'a parcel inside the bounds is kept; one outside names each side',
      () async {
        final f = await quoted();
        const parcel = ShippingParcel(
          garmentType: 'dress',
          weightG: 900,
          lengthCm: 45,
          widthCm: 32,
          heightCm: 9,
        );
        final saved = await f.setShippingParcel('req-apr-1033', parcel);
        expect(saved.shipping!.parcel, parcel);
        await expectLater(
          f.setShippingParcel(
            'req-apr-1033',
            parcel.copyWith(weightG: 10, heightCm: 500),
          ),
          refusing(OrderErrorCode.shippingInvalid, <String>[
            'weight_g',
            'height_cm',
          ]),
        );
      },
    );

    test(
      'the declaration is checked line by line and the HS code kept to digits',
      () async {
        final f = await quoted();
        const line = CustomsItem(
          description: 'Cotton dress',
          hsCode: '6204.42',
          originCountry: 'NG',
          quantity: 1,
          declaredCents: 3000000,
        );
        final saved = await f.setShippingCustoms('req-apr-1033', <CustomsItem>[
          line,
        ]);
        expect(saved.shipping!.customs.single.hsCode, '620442');
        await expectLater(
          f.setShippingCustoms(
            'req-apr-1033',
            <CustomsItem>[line.copyWith(hsCode: '12', declaredCents: 0)],
          ),
          refusing(OrderErrorCode.shippingInvalid, <String>[
            'customs[0].hs_code',
            'customs[0].declared_cents',
          ]),
        );
      },
    );

    test('only the designer may edit', () async {
      final f = await quoted();
      f.viewer = 'temi.adeyemi';
      await expectLater(
        f.setShippingParcel(
          'req-apr-1033',
          const ShippingParcel(
            garmentType: 'dress',
            weightG: 600,
            lengthCm: 40,
            widthCm: 30,
            heightCm: 8,
          ),
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('the HS picker lists each mapped code once, with what it is for', () {
      final options = hsCodeOptions(OrderRepositoryFake.garments);
      final codes = options.map((o) => o.code).toList();
      expect(codes.toSet().length, codes.length);
      expect(codes, containsAll(<String>['620442', '621139', '650500']));
      expect(
        options.firstWhere((o) => o.code == '620442').label,
        'Dress, cotton · Gown, cotton',
      );
    });
  });
}

void insuranceTests() {
  group('the declared value is never more than the order is worth', () {
    OrderRepositoryFake fake() => OrderRepositoryFake(
      now: () => DateTime.utc(2026, 12, 9, 12),
      shippingEnabled: true,
    );

    Future<OrderRepositoryFake> quoted() async {
      final f = fake();
      f.viewer = 'maisonadaora';
      await f.saveShipFrom(_lagos);
      f.viewer = 'temi.adeyemi';
      await f.updateDelivery('req-apr-1033', _usa);
      await f.quoteShipping('req-apr-1033');
      f.viewer = 'maisonadaora';
      return f;
    }

    CustomsItem line(int cents, {int quantity = 1}) => CustomsItem(
      description: 'Cotton dress',
      hsCode: '620442',
      originCountry: 'NG',
      quantity: quantity,
      declaredCents: cents,
    );

    test('a declaration above the price, or absurd, is refused', () async {
      final f = await quoted(); // priced at 4 000 000
      for (final items in <List<CustomsItem>>[
        <CustomsItem>[line(4000001)],
        <CustomsItem>[line(2500000, quantity: 2)],
        <CustomsItem>[line(100000000001)],
        <CustomsItem>[for (var i = 0; i < 21; i++) line(1000)],
      ]) {
        await expectLater(
          f.setShippingCustoms('req-apr-1033', items),
          throwsA(
            isA<OrderException>().having(
              (e) => e.code,
              'code',
              OrderErrorCode.shippingInvalid,
            ),
          ),
        );
      }
      final saved = await f.setShippingCustoms('req-apr-1033', <CustomsItem>[
        line(4000000),
      ]);
      expect(saved.shipping!.customs.single.declaredCents, 4000000);
    });

    test(
      'a change of declared value drops the rates and insures the new value',
      () async {
        final f = await quoted();
        f.viewer = 'temi.adeyemi';
        final q = await f.quoteShipping('req-apr-1033');
        await f.selectShipping('req-apr-1033', q.shipping!.rates.last.id);
        f.viewer = 'maisonadaora';
        final lowered = await f.setShippingCustoms(
          'req-apr-1033',
          <CustomsItem>[
            line(1000000),
          ],
        );
        expect(lowered.shipping!.rates, isEmpty);
        expect(lowered.shipping!.selected, isNull);
        f.viewer = 'temi.adeyemi';
        final again = await f.quoteShipping('req-apr-1033');
        final rate = again.shipping!.rates.last;
        expect(rate.insuredCents, 1000000);
        expect(rate.insuranceCents, 15000);
      },
    );
  });
}
