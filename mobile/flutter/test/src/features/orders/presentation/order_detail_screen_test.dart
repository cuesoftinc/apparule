import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/button_state.dart';
import '../../../../helpers/reduced_motion.dart';

/// The seeded orders with every measurement copy erased, as the API serves
/// a kept order of a deleted customer.
class _ErasedSnapshotOrders extends OrderRepositoryFake {
  @override
  Future<Order> order(String id) async => (await super.order(id)).copyWith(
    snapshot: const OrderSnapshot(method: '', measurements: []),
  );
}

/// One value read from photos beside one typed by the customer.
class _MixedSnapshotOrders extends OrderRepositoryFake {
  @override
  Future<Order> order(String id) async => (await super.order(id)).copyWith(
    snapshot: const OrderSnapshot(
      method: 'mediapipe_2d_v2',
      measurements: [
        SnapshotMeasurement(name: 'shoulder', valueCm: 33, source: 'pipeline'),
        SnapshotMeasurement(
          name: 'waist',
          valueCm: 80,
          source: 'manual_correction',
        ),
      ],
    ),
  );
}

/// A less certain photo value and a length to the floor, before the cut, seen
/// by [role].
class _MarkedSnapshotOrders extends OrderRepositoryFake {
  _MarkedSnapshotOrders(this.role);

  final OrderRole role;

  @override
  Future<Order> order(String id) async => (await super.order(id)).copyWith(
    viewerRole: role,
    snapshot: const OrderSnapshot(
      method: 'mediapipe_2d_v3',
      confirmBeforeCut: true,
      measurements: [
        SnapshotMeasurement(
          name: 'thigh',
          valueCm: 58.2,
          source: 'pipeline',
          lessCertain: true,
        ),
        SnapshotMeasurement(
          name: 'trouser_length',
          valueCm: 104.5,
          source: 'manual_correction',
          toFloor: true,
        ),
      ],
    ),
  );
}

/// C8 detail over the seeded fake: MI-14 TimelineConnector timeline,
/// frozen snapshot, MI-15 payment box (paying state, just-paid escrow
/// explainer), danger-ladder actions (armed sheets born DISARMED —
/// CLASS 5 arming tests, never defect-encoding tests), decline/dispute
/// surfacing, MI-17 typing hold-back and the MI-18 optimistic thread.
/// Every action asserts the REPOSITORY transition, not just the rendered
/// pill. 390px width; reduced motion (the MI-14 pulse repeats — the
/// primitives' §5 fallback renders static, motion is unit-covered).
void main() {
  Future<OrderRepositoryFake> bootToOrder(
    WidgetTester tester,
    String orderId, {
    String viewer = 'temi.adeyemi',
    OrderRepositoryFake? repository,
  }) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final orders = repository ?? OrderRepositoryFake(viewer: viewer);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: orders,
    );
    routerOf(tester).go(OrderDetailRoute(id: orderId).location);
    await tester.pumpAndSettle();
    return orders;
  }

  Finder pill(String label) =>
      find.descendant(of: find.byType(StatusPill), matching: find.text(label));

  Finder inSheet(String label) =>
      find.descendant(of: find.byType(Sheet), matching: find.text(label));

  group('#APR-1042 (in_progress, customer)', () {
    testWidgets('renders timeline, escrow box and the frozen snapshot', (
      tester,
    ) async {
      await bootToOrder(tester, 'req-apr-1042');

      // MI-14 timeline: the four events + the pending next step, on the
      // TimelineConnector ladder (D41).
      expect(find.text('Requested'), findsWidgets);
      expect(find.text('Quote sent · ₦45,000'), findsOneWidget);
      expect(find.text('Payment held in escrow'), findsOneWidget);
      expect(find.text('Shipped'), findsOneWidget);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.byType(TimelineConnector), findsWidgets);

      // MI-15 escrow-held box.
      expect(
        find.text('Your payment is held until you receive your order'),
        findsOneWidget,
      );

      // The immutable snapshot (order-lifecycle.md §2 privacy core) —
      // canonical 42.5/96.5 cm, inches display by default (A-9).
      expect(find.text('Measurement Snapshot'), findsOneWidget);
      expect(find.text('16.7 in'), findsOneWidget);
      expect(find.text('38.0 in'), findsOneWidget);
      expect(find.byType(AccuracyDisclaimer), findsOneWidget);

      // MI-17 thread narrates the order.
      expect(find.textContaining('Fabric cut today'), findsOneWidget);
    });

    testWidgets('photo values say so, typed ones say Manual', (
      tester,
    ) async {
      await bootToOrder(
        tester,
        'req-apr-1042',
        repository: _MixedSnapshotOrders(),
      );
      expect(find.byType(PhotoEstimateNote), findsOneWidget);
      final values = tester
          .widgetList<AppValueLine>(find.byType(AppValueLine))
          .map((line) => line.value);
      expect(values, containsAll(<String>['13.0 in', '31.5 in · Manual']));
    });

    for (final (role, line) in <(OrderRole, String)>[
      (
        OrderRole.designer,
        '* Please confirm this one with your customer before you cut.',
      ),
      (
        OrderRole.customer,
        '* This one is less certain. You may want to confirm it.',
      ),
    ]) {
      testWidgets('a less certain value is marked for the ${role.name}', (
        tester,
      ) async {
        await bootToOrder(
          tester,
          'req-apr-1042',
          repository: _MarkedSnapshotOrders(role),
        );
        expect(find.text(line), findsOneWidget);
        expect(find.byType(LessCertainNote), findsOneWidget);
        final lines = tester
            .widgetList<AppValueLine>(find.byType(AppValueLine))
            .map((line) => '${line.label}: ${line.value}');
        expect(
          lines,
          containsAll(<String>[
            'Thigh: 22.9 in *',
            'Trouser length, to the floor: 41.1 in · Manual',
          ]),
        );
      });
    }

    testWidgets('an erased measurement copy shows the empty snapshot', (
      tester,
    ) async {
      await bootToOrder(
        tester,
        'req-apr-1042',
        repository: _ErasedSnapshotOrders(),
      );

      expect(find.text('Measurement Snapshot'), findsOneWidget);
      expect(find.text('No measurements'), findsOneWidget);
      expect(
        find.text('This order’s measurement snapshot was deleted.'),
        findsOneWidget,
      );
      expect(find.textContaining('Frozen'), findsNothing);
      expect(find.byType(AccuracyDisclaimer), findsNothing);
      expect(find.text('16.7 in'), findsNothing);
      expect(find.textContaining('0001'), findsNothing);
    });

    testWidgets('the counterparty line opens their C9 profile', (tester) async {
      await bootToOrder(tester, 'req-apr-1042');

      // Web OrderDetailView parity: the counterparty links their
      // profile (live-QA sweep — the line rendered as static text).
      await tester.tap(find.bySemanticsLabel('View maisonadaora profile'));
      await tester.pumpAndSettle();

      final profile = tester.widget<PublicProfileScreen>(
        find.byType(PublicProfileScreen),
      );
      expect(profile.username, 'maisonadaora');
    });

    testWidgets('the dispute sheet is born DISARMED: the destructive '
        'confirm stays disabled until a reason is deliberately picked '
        '(CLASS 5)', (tester) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');

      await tester.tap(find.text('Something Wrong?'));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsOneWidget);
      expect(find.text('What Happened?'), findsOneWidget);

      // Born disarmed: placeholder up, CTA dead (D11).
      expect(find.text('What went wrong?'), findsOneWidget);
      expect(buttonEnabled(tester, 'Open Dispute'), isFalse);

      // A deliberate pick arms the confirm.
      await tester.tap(find.text('What went wrong?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not as described').last);
      await tester.pumpAndSettle();
      expect(buttonEnabled(tester, 'Open Dispute'), isTrue);

      await tester.tap(find.text('Open Dispute'));
      await tester.pumpAndSettle();

      expect(pill('Disputed'), findsOneWidget);
      expect(find.text('Funds frozen'), findsOneWidget);
      final order = await repository.order('req-apr-1042');
      expect(order.status, OrderStatus.disputed);
      // The PICKED reason — never a silently-applied default.
      expect(order.dispute?.reason, DisputeReason.notAsDescribed);
    });
  });

  group('#APR-1042 fifteen days past due (refund open)', () {
    OrderRepositoryFake overdue({String viewer = 'temi.adeyemi'}) =>
        OrderRepositoryFake(
          viewer: viewer,
          overdueOrderIds: const <String>{'req-apr-1042'},
        );

    testWidgets('the shopper sees the refund banner and the timeline row', (
      tester,
    ) async {
      await bootToOrder(tester, 'req-apr-1042', repository: overdue());

      expect(find.text('Refund available'), findsOneWidget);
      expect(
        find.textContaining('more than 14 days past its due date'),
        findsOneWidget,
      );
      expect(find.text('Request Refund'), findsOneWidget);
      expect(find.text('Refund Opened'), findsOneWidget);
    });

    testWidgets('Request Refund asks first, then opens an overdue dispute', (
      tester,
    ) async {
      final repository = await bootToOrder(
        tester,
        'req-apr-1042',
        repository: overdue(),
      );

      await tester.tap(find.text('Request Refund'));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsOneWidget);
      expect(inSheet('Request Refund?'), findsOneWidget);
      // Asking is not sending.
      expect(
        (await repository.order('req-apr-1042')).status,
        OrderStatus.inProgress,
      );

      await tester.tap(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.text('Request Refund'),
        ),
      );
      await tester.pumpAndSettle();

      expect(pill('Disputed'), findsOneWidget);
      final order = await repository.order('req-apr-1042');
      expect(order.status, OrderStatus.disputed);
      expect(order.dispute?.reason, DisputeReason.overdue);
      expect(order.refundOpen, isFalse);
    });

    testWidgets('the designer is told, and has no refund button', (
      tester,
    ) async {
      await bootToOrder(
        tester,
        'req-apr-1042',
        repository: overdue(viewer: 'maisonadaora'),
      );

      expect(find.text('Refund open'), findsOneWidget);
      expect(find.text('Request Refund'), findsNothing);
    });

    testWidgets('an order that is not 14 days late offers no refund', (
      tester,
    ) async {
      await bootToOrder(tester, 'req-apr-1042');

      expect(find.text('Refund available'), findsNothing);
      expect(find.text('Request Refund'), findsNothing);
    });
  });

  testWidgets('#APR-1033 (quoted): the MI-15 pay CTA holds escrow', (
    tester,
  ) async {
    final repository = await bootToOrder(tester, 'req-apr-1033');

    expect(find.text('Reject Quote'), findsOneWidget); // quiet-danger
    await tester.tap(find.text('Pay ₦40,000'));
    await tester.pumpAndSettle();

    expect(pill('Paid'), findsOneWidget);
    expect(
      find.text('Your payment is held until you receive your order'),
      findsOneWidget,
    );
    expect(
      (await repository.order('req-apr-1033')).payment?.state,
      PaymentState.held,
    );
    // MI-15 (D64): the escrow explainer expands on the JUST-PAID moment.
    expect(
      find.textContaining('Your money stays with Apparule'),
      findsOneWidget,
    );
  });

  testWidgets('MI-15 (D07): paying drives the inline spinner state and a '
      'double tap cannot double-charge', (tester) async {
    final repository = _GatedPayRepository();
    await bootToOrder(tester, 'req-apr-1033', repository: repository);

    await tester.tap(find.text('Pay ₦40,000'));
    await tester.pump();

    // The box is in the `paying` cell while the future is in flight —
    // the CTA swaps its label for the inline spinner.
    expect(find.text('Confirming payment with your bank…'), findsOneWidget);
    final payingCta = find.byWidgetPredicate(
      (widget) => widget is Button && widget.label == 'Paying',
    );
    expect(payingCta, findsOneWidget);
    expect(tester.widget<Button>(payingCta).loading, isTrue);

    // Second tap while in flight: guarded no-op — no unhandled
    // paid→paid StateError, no second charge.
    await tester.tap(payingCta, warnIfMissed: false);
    await tester.pump();
    expect(repository.payCalls, 1);

    repository.payGate.complete();
    await tester.pumpAndSettle();
    expect(pill('Paid'), findsOneWidget);
    expect(
      find.text('Your payment is held until you receive your order'),
      findsOneWidget,
    );
  });

  testWidgets('MI-15 (D64): a seeded paid order does NOT show the '
      'first-payment escrow explainer on re-entry', (tester) async {
    await bootToOrder(tester, 'req-apr-1036');

    expect(
      find.text('Your payment is held until you receive your order'),
      findsOneWidget,
    );
    expect(find.textContaining('Your money stays with Apparule'), findsNothing);
  });

  testWidgets('#APR-1044 (shipped): confirm delivery passes the ARMED '
      'sheet before the payout releases (D08)', (tester) async {
    final repository = await bootToOrder(tester, 'req-apr-1044');

    expect(find.text('Shipped · GIG-5567-LAG'), findsOneWidget);
    await tester.tap(find.text('Confirm Delivery'));
    await tester.pumpAndSettle();

    // The armed rung: nothing released yet, the sheet explains the
    // irreversible release.
    expect(find.byType(Sheet), findsOneWidget);
    expect(find.text('Confirm Delivery?'), findsOneWidget);
    expect(
      find.textContaining('This releases the payout to iyabo.asooke'),
      findsOneWidget,
    );
    expect(
      (await repository.order('req-apr-1044')).status,
      OrderStatus.shipped,
    );

    await tester.tap(inSheet('Confirm Delivery'));
    await tester.pumpAndSettle();

    expect(pill('Delivered'), findsOneWidget);
    expect(find.text('Payment released'), findsOneWidget);
    expect(
      (await repository.order('req-apr-1044')).payment?.state,
      PaymentState.released,
    );
  });

  testWidgets('#APR-1031 (requested): withdraw is armed — Cancel keeps '
      'the order, confirm cancels it (D09)', (tester) async {
    final repository = await bootToOrder(tester, 'req-apr-1031');

    await tester.tap(find.text('Withdraw Request'));
    await tester.pumpAndSettle();
    expect(find.text('Withdraw This Request?'), findsOneWidget);

    // Backing out of the armed sheet leaves the order untouched.
    await tester.tap(inSheet('Cancel'));
    await tester.pumpAndSettle();
    expect(
      (await repository.order('req-apr-1031')).status,
      OrderStatus.requested,
    );

    await tester.tap(find.text('Withdraw Request'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet('Withdraw Request'));
    await tester.pumpAndSettle();

    expect(pill('Cancelled'), findsOneWidget);
    expect(
      (await repository.order('req-apr-1031')).status,
      OrderStatus.cancelled,
    );
  });

  testWidgets('#APR-1033 (quoted): the customer row reads "Reject quote" '
      'and the armed sheet names the rejection (D09)', (tester) async {
    final repository = await bootToOrder(tester, 'req-apr-1033');

    expect(find.text('Withdraw Request'), findsNothing);
    await tester.tap(find.text('Reject Quote'));
    await tester.pumpAndSettle();
    expect(find.text('Reject This Quote?'), findsOneWidget);

    await tester.tap(inSheet('Reject Quote'));
    await tester.pumpAndSettle();

    expect(pill('Cancelled'), findsOneWidget);
    expect(
      (await repository.order('req-apr-1033')).status,
      OrderStatus.cancelled,
    );
  });

  testWidgets('D39: a failed lifecycle transition surfaces the failure '
      'toast instead of a silent StateError', (tester) async {
    final repository = await bootToOrder(tester, 'req-apr-1044');
    repository.failNext = StateError('transition raced');

    await tester.tap(find.text('Confirm Delivery'));
    await tester.pumpAndSettle();
    await tester.tap(inSheet('Confirm Delivery'));
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong — try again.'), findsOneWidget);
    expect(pill('Shipped'), findsOneWidget); // nothing moved
    expect(
      (await repository.order('req-apr-1044')).status,
      OrderStatus.shipped,
    );
  });

  group('designer view (viewer=iyabo.asooke / maisonadaora)', () {
    testWidgets('#APR-1031: the decline sheet is born DISARMED and the '
        'note rides the repository call (D04/D12)', (tester) async {
      final repository = await bootToOrder(
        tester,
        'req-apr-1031',
        viewer: 'iyabo.asooke',
      );

      expect(find.text('Customer · temi.adeyemi'), findsOneWidget);
      expect(find.text('Send Quote'), findsOneWidget);

      await tester.tap(find.text('Decline Request'));
      await tester.pumpAndSettle();
      expect(find.text('Decline This Request'), findsOneWidget);

      // Born disarmed (D12): placeholder up, destructive CTA dead —
      // "reason required" never degrades to "default silently applied".
      expect(find.text('Why are you declining?'), findsOneWidget);
      expect(
        buttonEnabled(tester, 'Decline Request', within: find.byType(Sheet)),
        isFalse,
      );

      await tester.tap(find.text('Why are you declining?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Budget too low').last);
      await tester.pumpAndSettle();
      expect(
        buttonEnabled(tester, 'Decline Request', within: find.byType(Sheet)),
        isTrue,
      );

      // D04: the optional note is captured, not silently discarded.
      await tester.enterText(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.byType(TextField),
        ),
        'Half my usual rate — sorry!',
      );
      await tester.tap(inSheet('Decline Request'));
      await tester.pumpAndSettle();

      expect(pill('Declined'), findsOneWidget);
      final order = await repository.order('req-apr-1031');
      expect(order.status, OrderStatus.declined);
      expect(order.declineReason, DeclineReason.budgetTooLow);
      expect(order.declineNote, 'Half my usual rate — sorry!');
    });

    testWidgets('#APR-1033: requote while quoted — Edit quote opens the '
        'prefilled sheet and replaces the amount (D06)', (tester) async {
      final repository = await bootToOrder(
        tester,
        'req-apr-1033',
        viewer: 'maisonadaora',
      );

      // The designer finally has a path to edit a live quote.
      expect(find.text('Quote sent · ₦40,000'), findsWidgets);
      await tester.tap(find.text('Edit quote'));
      await tester.pumpAndSettle();

      expect(find.text('Send a Quote'), findsOneWidget);
      // Prefilled with the CURRENT quote (naira units).
      expect(find.text('40000'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.byType(TextField),
        ),
        '52,000',
      );
      await tester.pumpAndSettle();
      await tester.tap(inSheet('Send Quote'));
      await tester.pumpAndSettle();

      final order = await repository.order('req-apr-1033');
      // Requote replaces the amount WITHOUT a transition
      // (flows/designer.md §2).
      expect(order.status, OrderStatus.quoted);
      expect(order.quoteCents, 5200000);
      expect(pill('Quoted'), findsOneWidget);
    });

    testWidgets('#APR-1042: mark shipped goes through the ship sheet — '
        'tracking is finally enterable (D10)', (tester) async {
      final repository = await bootToOrder(
        tester,
        'req-apr-1042',
        viewer: 'maisonadaora',
      );

      await tester.tap(find.text('Mark Shipped'));
      await tester.pumpAndSettle();
      expect(find.text('Tracking Number (Optional)'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.byType(TextField),
        ),
        'GIG-9001-LAG',
      );
      // The sheet title shares the CTA's label — target the Button.
      await tester.tap(
        find.descendant(
          of: find.byType(Sheet),
          matching: find.widgetWithText(Button, 'Mark Shipped'),
        ),
      );
      await tester.pumpAndSettle();

      expect(pill('Shipped'), findsOneWidget);
      final order = await repository.order('req-apr-1042');
      expect(order.status, OrderStatus.shipped);
      expect(order.tracking, 'GIG-9001-LAG');
      expect(find.text('Shipped · GIG-9001-LAG'), findsOneWidget);
    });
  });

  group('D43: decline/dispute reasons surface to the counterparty', () {
    testWidgets('#APR-1012 (declined) renders the reason line', (tester) async {
      await bootToOrder(tester, 'req-apr-1012');
      expect(find.text('Declined: Fully booked this month'), findsOneWidget);
    });

    testWidgets('#APR-1018 (disputed) renders reason + detail', (tester) async {
      await bootToOrder(tester, 'req-apr-1018');
      expect(
        find.textContaining('Dispute open (Not as described)'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Colours differ from the reference photos'),
        findsOneWidget,
      );
    });
  });

  group('MI-17/MI-18 thread', () {
    testWidgets('the scripted reply hides behind the typing pulse before '
        'revealing (D13)', (tester) async {
      await bootToOrder(tester, 'req-apr-1031');

      await tester.enterText(
        find.byType(TextField),
        'Can you match the post fabric?',
      );
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      // Optimistic frame: the own bubble is already on stage (D40).
      await tester.pump();
      expect(
        find.textContaining('Can you match the post fabric?'),
        findsOneWidget,
      );

      // Server echo lands; the counterparty is "responding…" — the
      // scripted reply is HELD BACK, not popped in the same frame.
      await tester.pump();
      await tester.pump();
      expect(find.byType(TypingBubble), findsOneWidget);
      expect(find.textContaining('Got it — thanks!'), findsNothing);

      // The MI-17 hold-back elapses: pulse down, reply up.
      await tester.pump(const Duration(milliseconds: 1600));
      expect(find.byType(TypingBubble), findsNothing);
      expect(find.textContaining('Got it — thanks!'), findsOneWidget);
    });

    testWidgets('a sent message scrolls into view below a long order', (
      tester,
    ) async {
      await bootToOrder(tester, 'req-apr-1018');
      tester.view
        ..devicePixelRatio = 3
        ..physicalSize = const Size(1170, 1800);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Any progress photos?');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Any progress photos?'), findsOneWidget);
      final position = tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      expect(position.maxScrollExtent, greaterThan(0));
      expect(position.pixels, greaterThanOrEqualTo(position.maxScrollExtent));
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
    });

    testWidgets('a failed send keeps the text on stage with retry '
        '(D40, MI-18)', (tester) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');
      repository.failNext = StateError('network down');

      await tester.enterText(find.byType(TextField), 'Any progress photos?');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      await tester.pumpAndSettle();

      // The text SURVIVES in the failed bubble, with the retry
      // affordance — never silently discarded.
      expect(find.textContaining('Any progress photos?'), findsOneWidget);
      expect(find.text('Couldn’t send — tap to retry'), findsOneWidget);

      // Retry re-sends the same body (the seam has disarmed).
      await tester.tap(find.text('Couldn’t send — tap to retry'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Any progress photos?'), findsOneWidget);
      expect(find.text('Couldn’t send — tap to retry'), findsNothing);
      // Flush the MI-17 hold-back the successful send scheduled.
      await tester.pump(const Duration(milliseconds: 1600));
      await tester.pumpAndSettle();
    });
  });

  group('a 429 on a thread message (#437)', () {
    testWidgets('says to slow down and keeps the failed bubble', (
      tester,
    ) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');
      repository.failNext = RateLimitedError('too many');

      await tester.enterText(find.byType(TextField), 'One more thing');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'You’re sending messages too fast. Wait a moment and try again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Couldn’t send — tap to retry'), findsOneWidget);
    });
  });

  group('thread photos (#398)', () {
    testWidgets('a picked photo stages, goes with its caption and draws in '
        'the bubble', (tester) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');

      await tester.tap(find.bySemanticsLabel('Photos'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        expect(
          find.byKey(ValueKey<String>('order-staged-photo-$i')),
          findsOneWidget,
        );
      }

      await tester.enterText(find.byType(TextField), 'Ivory, like this');
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('Send message'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('order-staged-photo-0')),
        findsNothing,
      );
      expect(find.textContaining('Ivory, like this'), findsOneWidget);
      final thread = await repository.messages('req-apr-1042');
      expect(thread.last.imageUrls, hasLength(3));
      expect(thread.last.body, 'Ivory, like this');
      // Three pictures draw as a grid in the one bubble (only it has a
      // third picture).
      expect(
        find.byKey(const ValueKey<String>('order-thread-photo-2')),
        findsOneWidget,
      );
    });

    testWidgets('a staged photo can be removed before it goes', (tester) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');
      final before = (await repository.messages('req-apr-1042')).length;

      await tester.tap(find.bySemanticsLabel('Photos'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.bySemanticsLabel('Remove Photo').first);
        await tester.pumpAndSettle();
      }

      expect(
        find.byKey(const ValueKey<String>('order-staged-photo-0')),
        findsNothing,
      );
      // With no text and no photo Send is gone, so nothing can go.
      expect(find.bySemanticsLabel('Send message'), findsNothing);
      expect((await repository.messages('req-apr-1042')).length, before);
    });

    testWidgets('a removed photo leaves the others staged', (tester) async {
      await bootToOrder(tester, 'req-apr-1042');

      await tester.tap(find.bySemanticsLabel('Photos'));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Remove Photo').first);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('order-staged-photo-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('order-staged-photo-2')),
        findsNothing,
      );
    });

    testWidgets('a failed photo send keeps the photo with retry', (
      tester,
    ) async {
      final repository = await bootToOrder(tester, 'req-apr-1042');
      final before = (await repository.messages('req-apr-1042')).length;

      await tester.tap(find.bySemanticsLabel('Photos'));
      await tester.pumpAndSettle();
      repository.failNext = StateError('network down');
      await tester.tap(find.bySemanticsLabel('Send message'));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t send — tap to retry'), findsOneWidget);
      expect((await repository.messages('req-apr-1042')).length, before);

      await tester.tap(find.text('Couldn’t send — tap to retry'));
      await tester.pumpAndSettle();

      expect(find.text('Couldn’t send — tap to retry'), findsNothing);
      final thread = await repository.messages('req-apr-1042');
      expect(thread.length, before + 1);
      expect(thread.last.imageUrls, hasLength(3));
    });
  });
}

/// D07's pending-future gate: `pay` blocks on [payGate] so the test can
/// hold the MI-15 `paying` state on stage and prove the double-tap guard
/// (the CLASS 2 Completer recipe).
class _GatedPayRepository extends OrderRepositoryFake {
  final Completer<void> payGate = Completer<void>();
  int payCalls = 0;

  @override
  Future<Order> pay(String id) async {
    payCalls++;
    await payGate.future;
    return super.pay(id);
  }
}
