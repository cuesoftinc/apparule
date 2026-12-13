import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/presentation/shipping_widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/icon_action.dart';
import '../../../../helpers/pump_app.dart';

OrderShipping _shipping({
  String? trackingUrl,
  String? labelUrl,
  String? invoiceUrl,
  String? labelFormat,
}) => OrderShipping(
  international: true,
  currency: 'NGN',
  rates: const <ShippingRate>[],
  dutiesPayer: DutiesPayer.buyerAtDelivery,
  dutiesNote: '',
  status: ShipmentStatus.labelCreated,
  events: const <TrackingEvent>[],
  customs: const <CustomsItem>[],
  carrier: 'DHLExpress',
  trackingNumber: 'EZ1059',
  trackingUrl: trackingUrl,
  labelUrl: labelUrl,
  invoiceUrl: invoiceUrl,
  labelFormat: labelFormat,
);

void main() {
  group('the carrier tracking link', () {
    testWidgets('opens the carrier page when the shipment has one', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpApp(
        TrackingTimeline(
          shipping: _shipping(trackingUrl: 'https://track.example/EZ1059'),
          open: (url) async {
            opened.add(url);
            return true;
          },
        ),
        reducedMotion: true,
      );
      expect(find.text('Track on Carrier Site'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('tracking-carrier-link')),
      );
      await tester.pump();
      expect(opened, <Uri>[Uri.parse('https://track.example/EZ1059')]);
    });

    testWidgets('is absent when the carrier gave no page', (tester) async {
      await tester.pumpApp(
        TrackingTimeline(shipping: _shipping()),
        reducedMotion: true,
      );
      expect(find.text('Track on Carrier Site'), findsNothing);
    });
  });

  group('the designer shipping documents', () {
    testWidgets('open the label and the invoice from their links', (
      tester,
    ) async {
      final opened = <Uri>[];
      await tester.pumpApp(
        ShippingDocuments(
          shipping: _shipping(
            labelUrl: 'https://files.example/label.pdf',
            labelFormat: 'PDF',
            invoiceUrl: 'https://files.example/invoice.pdf',
          ),
          open: (url) async {
            opened.add(url);
            return true;
          },
        ),
        reducedMotion: true,
      );
      expect(find.text('Shipping Label'), findsOneWidget);
      expect(iconAction('Download Label · PDF'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('label-download')));
      await tester.tap(find.byKey(const ValueKey<String>('invoice-download')));
      await tester.pump();
      expect(opened, <Uri>[
        Uri.parse('https://files.example/label.pdf'),
        Uri.parse('https://files.example/invoice.pdf'),
      ]);
    });

    testWidgets(
      'have no invoice button without an invoice, and no label before one',
      (tester) async {
        await tester.pumpApp(
          ShippingDocuments(
            shipping: _shipping(labelUrl: 'https://files.example/label.pdf'),
          ),
          reducedMotion: true,
        );
        expect(
          find.byKey(const ValueKey<String>('invoice-download')),
          findsNothing,
        );
        await tester.pumpApp(
          ShippingDocuments(shipping: _shipping()),
          reducedMotion: true,
        );
        expect(
          find.byKey(const ValueKey<String>('shipping-documents')),
          findsNothing,
        );
      },
    );
  });
}
