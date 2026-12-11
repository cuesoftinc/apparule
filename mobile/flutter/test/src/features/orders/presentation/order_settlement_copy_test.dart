import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/orders/data/order_repository_api.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/order_settlement_copy.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _json({
  String status = 'shipped',
  Map<String, Object?> payment = const <String, Object?>{},
  Map<String, Object?>? shipping,
  String? autoReleaseAt,
}) => {
  'id': 'r-1',
  'order_number': 'APR-1042',
  'status': status,
  'created_at': '2026-12-01T10:00:00Z',
  'quote_cents': 20000,
  'currency': 'USD',
  'post': {'id': 'p-1', 'caption': 'Agbada set', 'thumb_url': ''},
  'customer': {'id': 'u-customer', 'username': 'temi'},
  'designer': {'id': 'u-designer', 'username': 'maisonadaora'},
  'snapshot': {
    'values': {'measurements': <Object>[]},
  },
  'events': <Object>[],
  'payment': {
    'state': 'held',
    'amount_cents': 20000,
    'platform_fee_cents': 2000,
    ...payment,
  },
  'shipping': ?shipping,
  'auto_release_at': ?autoReleaseAt,
};

Map<String, Object?> _shipping(String status) => {
  'international': true,
  'currency': 'USD',
  'rates': <Object>[],
  'duties_payer': 'buyer_at_delivery',
  'duties_note': '',
  'status': status,
  'events': <Object>[],
  'customs': <Object>[],
  'carrier': 'fake',
  'tracking_number': 'FK1059',
};

void main() {
  final l10n = AppLocalizationsEn();
  FormatLocale.language = 'en';

  group('release date', () {
    test('counts from shipping until the carrier reports a delivery', () {
      final order = orderFromJson(_json(), OrderRole.customer);
      expect(releaseWhen(l10n, order), '14 days after shipping');
    });

    test('names the date counted from the carrier delivery', () {
      final at = DateTime.utc(2026, 12, 23, 12);
      final order = orderFromJson(
        _json(
          shipping: _shipping('delivered'),
          autoReleaseAt: at.toIso8601String(),
        ),
        OrderRole.customer,
      );
      expect(
        releaseWhen(l10n, order),
        'on ${formatMonthDay(at.toLocal())}, '
        '14 days after the carrier delivered it',
      );
    });
  });

  group('settlement notice', () {
    test('is absent while nothing touched the payment', () {
      final order = orderFromJson(_json(), OrderRole.customer);
      expect(settlementNotice(l10n, order), isNull);
    });

    test('names the amount a partial refund returned, to each side', () {
      final json = _json(
        status: 'delivered',
        payment: {'refunded_cents': 5000},
      );
      final customer = orderFromJson(json, OrderRole.customer);
      final designer = orderFromJson(json, OrderRole.designer);
      expect(
        settlementNotice(l10n, customer)!.body,
        r'$50 of your payment was returned to you.',
      );
      expect(
        settlementNotice(l10n, designer)!.body,
        r'$50 of the payment was returned to temi.',
      );
    });

    test('freezes on an open card dispute and reports how it ended', () {
      OrderPayment? read(String state) => orderFromJson(
        _json(payment: {'chargeback': state}),
        OrderRole.designer,
      ).payment;
      expect(read('open')!.chargeback, PaymentChargeback.open);
      final open = settlementNotice(
        l10n,
        orderFromJson(
          _json(payment: {'chargeback': 'open'}),
          OrderRole.designer,
        ),
      )!;
      expect(open.alert, isTrue);
      expect(open.body, contains('frozen'));
      final lost = settlementNotice(
        l10n,
        orderFromJson(
          _json(payment: {'chargeback': 'lost'}),
          OrderRole.designer,
        ),
      )!;
      expect(lost.alert, isFalse);
      expect(lost.body, contains('customer’s favour'));
      final won = settlementNotice(
        l10n,
        orderFromJson(
          _json(payment: {'chargeback': 'won'}),
          OrderRole.customer,
        ),
      )!;
      expect(won.body, contains('payment stands'));
      expect(read('something-new'), isNotNull);
      expect(read('something-new')!.chargeback, isNull);
    });
  });
}
