import 'package:apparule/l10n/generated/app_localizations_en.dart';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'adaptive_orders_cases.dart';

const Size _ipad = Size(744, 1133);
const String _held = 'Your payment is held until you receive your order';

/// The iPad order page tells each side where the payment is (R48): the
/// shopper that it is held until they receive the order, the designer that it
/// is held until delivery, and both that a dispute keeps it held.
void main() {
  group('iPad order notices say the payment is held', () {
    for (final status in <String>['paid', 'in_progress', 'shipped']) {
      testWidgets('$status: the shopper is told it is held until they receive '
          'the order', (tester) async {
        await bootOrders(tester, _ipad, '/orders/${orderIds[status]}');
        expect(find.textContaining(_held), findsOneWidget);
      });
    }

    testWidgets('shipped also says when it releases itself', (tester) async {
      await bootOrders(tester, _ipad, '/orders/${orderIds['shipped']}');
      expect(find.textContaining('14 days after shipping'), findsOneWidget);
    });

    testWidgets('a dispute keeps the payment held until support decides', (
      tester,
    ) async {
      await bootOrders(tester, _ipad, '/orders/${orderIds['disputed']}');
      expect(
        find.textContaining('The payment stays held until they decide'),
        findsOneWidget,
      );
    });

    test('the designer reads that the payment waits for delivery', () {
      final l10n = AppLocalizationsEn();
      expect(l10n.padNoticeDPaidBody, contains('held until delivery'));
      final shipped = l10n.padNoticeDShippedBody(l10n.releaseWhenAfterShipping);
      expect(shipped, contains('14 days after shipping'));
      expect(shipped, isNot(contains(_held)));
    });

    testWidgets('a delivered order does not claim the payment is held', (
      tester,
    ) async {
      await bootOrders(tester, _ipad, '/orders/${orderIds['delivered']}');
      expect(find.textContaining(_held), findsNothing);
    });
  });
}
