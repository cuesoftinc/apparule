import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('PaymentBox', () {
    Widget box({
      required PaymentBoxState state,
      required PaymentRole role,
      bool feeRefunded = false,
      bool showEscrowExplainer = false,
      VoidCallback? onPay,
      ValueChanged<String>? onAction,
    }) {
      return SingleChildScrollView(
        child: SizedBox(
          width: 360,
          child: PaymentBox(
            currency: 'NGN',
            state: state,
            role: role,
            quoteCents: 4500000,
            feeRefunded: feeRefunded,
            showEscrowExplainer: showEscrowExplainer,
            onPay: onPay,
            onAction: onAction,
          ),
        ),
      );
    }

    testWidgets('its words follow the chosen language', (tester) async {
      await tester.pumpApp(
        box(state: PaymentBoxState.disputeFrozen, role: PaymentRole.customer),
        locale: const Locale('ar'),
      );

      expect(find.text('Funds frozen'), findsNothing);
      expect(find.text('الأموال مجمّدة'), findsOneWidget);
    });

    testWidgets('quoted × customer itemizes the fee and pays', (tester) async {
      var pays = 0;
      await tester.pumpApp(
        box(
          state: PaymentBoxState.quoted,
          role: PaymentRole.customer,
          onPay: () => pays++,
        ),
      );

      expect(find.text('Quote · ₦45,000'), findsOneWidget);
      expect(
        find.text(
          'Includes 10% platform fee · ₦4,500\n'
          "Paystack's processing fee is added at checkout and isn't "
          'refundable.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Pay ₦45,000'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(pays, 1);
    });

    testWidgets("the server's word decides whether the fee is said to be "
        'kept', (tester) async {
      Widget quoted({required bool feeRefunded}) => box(
        state: PaymentBoxState.quoted,
        role: PaymentRole.customer,
        feeRefunded: feeRefunded,
      );

      await tester.pumpApp(quoted(feeRefunded: false));
      expect(find.textContaining("isn't refundable"), findsOneWidget);

      await tester.pumpApp(quoted(feeRefunded: true));
      expect(find.textContaining('refundable'), findsNothing);
      expect(
        find.text(
          'Includes 10% platform fee · ₦4,500\n'
          "Paystack's processing fee is added at checkout.",
        ),
        findsOneWidget,
      );
    });

    testWidgets('quoted × designer shows the net line and edit CTA', (
      tester,
    ) async {
      final actions = <String>[];
      await tester.pumpApp(
        box(
          state: PaymentBoxState.quoted,
          role: PaymentRole.designer,
          onAction: actions.add,
        ),
      );

      expect(
        find.text('You receive ₦40,500 after the 10% platform fee'),
        findsOneWidget,
      );

      await tester.tap(find.text('Edit quote'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(actions, <String>['Edit quote']);
    });

    testWidgets('dispute-frozen CTA label follows the role', (tester) async {
      await tester.pumpApp(
        box(
          state: PaymentBoxState.disputeFrozen,
          role: PaymentRole.customer,
          onAction: (_) {},
        ),
      );
      expect(find.text('View dispute'), findsOneWidget);

      await tester.pumpApp(
        box(
          state: PaymentBoxState.disputeFrozen,
          role: PaymentRole.designer,
          onAction: (_) {},
        ),
      );
      expect(find.text('Respond to dispute'), findsOneWidget);
    });

    group('prop-contract (CLASS 3): null handler ⇒ no control', () {
      testWidgets(
        'quiet CTAs hide without onAction — no dead Edit '
        'quote / View payout / dispute buttons (D06/D42)', //
        (tester) async {
          for (final (state, role, label)
              in <(PaymentBoxState, PaymentRole, String)>[
                (PaymentBoxState.quoted, PaymentRole.designer, 'Edit quote'),
                (PaymentBoxState.released, PaymentRole.designer, 'View payout'),
                (
                  PaymentBoxState.disputeFrozen,
                  PaymentRole.customer,
                  'View dispute',
                ),
                (
                  PaymentBoxState.disputeFrozen,
                  PaymentRole.designer,
                  'Respond to dispute',
                ),
              ]) {
            await tester.pumpApp(box(state: state, role: role));
            expect(
              find.text(label),
              findsNothing,
              reason: '$state × $role must hide its CTA without onAction',
            );
          }
        },
      );

      testWidgets('the pay CTA hides without onPay…', (tester) async {
        await tester.pumpApp(
          box(state: PaymentBoxState.quoted, role: PaymentRole.customer),
        );
        expect(find.text('Pay ₦45,000'), findsNothing);
      });

      testWidgets('…but the paying spinner renders regardless — loading '
          'is state, not an affordance (D07)', (tester) async {
        await tester.pumpApp(
          box(state: PaymentBoxState.paying, role: PaymentRole.customer),
        );
        // The loading Button swaps its label for the spinner; the
        // semantics label still announces it.
        expect(
          find.byWidgetPredicate(
            (widget) => widget is Button && widget.label == 'Paying',
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets('escrow explainer expands on first payment (MI-15)', (
      tester,
    ) async {
      await tester.pumpApp(
        box(
          state: PaymentBoxState.escrowHeld,
          role: PaymentRole.customer,
          showEscrowExplainer: true,
        ),
      );

      expect(
        find.text('Your payment is held until you receive your order'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your money stays with Apparule'),
        findsOneWidget,
      );
    });

    testWidgets('escrow-held tells each side when the money moves', (
      tester,
    ) async {
      await tester.pumpApp(
        box(state: PaymentBoxState.escrowHeld, role: PaymentRole.customer),
      );
      expect(
        find.text('Your payment is held until you receive your order'),
        findsOneWidget,
      );
      expect(find.textContaining('14 days after shipping'), findsOneWidget);

      await tester.pumpApp(
        box(state: PaymentBoxState.escrowHeld, role: PaymentRole.designer),
      );
      expect(find.text('₦40,500 is pending until delivery'), findsOneWidget);
    });

    testWidgets('a disputed payment stays held until support decides', (
      tester,
    ) async {
      await tester.pumpApp(
        box(state: PaymentBoxState.disputeFrozen, role: PaymentRole.customer),
      );
      expect(find.text('Funds frozen'), findsOneWidget);
      expect(
        find.text('Your payment stays held while support reviews the dispute'),
        findsOneWidget,
      );
    });
  });
}
