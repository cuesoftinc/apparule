import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/reduced_motion.dart';

/// C8 list over the seeded fake: the ten-state chip ladder, contextual
/// actions, B3 role tabs (designer side only when it exists). 390px
/// width; tall viewport so the whole seeded book builds.
void main() {
  Future<void> bootToOrders(
    WidgetTester tester, {
    OrderRepositoryFake? orderRepository,
    EarningsRepositoryFake? earningsRepository,
  }) async {
    // The C8 detail (a row-tap away) hosts the repeating MI-14 pulse —
    // §5 reduced motion keeps pumpAndSettle terminating.
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: orderRepository,
      earningsRepository: earningsRepository,
    );
    routerOf(tester).go(const OrdersRoute().location);
    await tester.pumpAndSettle();
  }

  testWidgets('renders all ten lifecycle states as chips at 390px '
      'without overflow', (tester) async {
    await bootToOrders(tester);

    // One pill per seeded state (§6: every StatusPill renders from boot).
    for (final label in <String>[
      'Requested',
      'Quoted',
      'Paid',
      'In Progress',
      'Shipped',
      'Delivered',
      'Refunded',
      'Declined',
      'Disputed',
      'Cancelled',
    ]) {
      expect(
        find.descendant(
          of: find.byType(StatusPill),
          matching: find.text(label),
        ),
        findsOneWidget,
        reason: '$label chip must render from seed',
      );
    }
  });

  testWidgets('contextual actions ride the state (canvas C8-orders)', (
    tester,
  ) async {
    await bootToOrders(tester);

    expect(find.text('Pay ₦40,000'), findsOneWidget); // quoted #APR-1033
    expect(find.text('Confirm Delivery'), findsOneWidget); // shipped
    expect(find.text('View Updates'), findsWidgets);

    // The §6 test user is customer-only — no role tabs (B3 rule).
    expect(find.text('As Designer'), findsNothing);
  });

  testWidgets('a row opens the detail', (tester) async {
    await bootToOrders(tester);

    await tester.tap(find.text('Pay ₦40,000'));
    await tester.pumpAndSettle();

    expect(find.byType(OrderDetailScreen), findsOneWidget);
  });

  testWidgets('a designer viewer gets the role tabs over the same seed', (
    tester,
  ) async {
    await bootToOrders(
      tester,
      orderRepository: OrderRepositoryFake(viewer: 'iyabo.asooke'),
    );

    expect(find.text('As Customer'), findsOneWidget);
    expect(find.text('As Designer'), findsOneWidget);

    // Customer side: iyabo commissioned nothing.
    expect(find.byType(EmptyState), findsOneWidget);

    await tester.tap(find.text('As Designer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Customer · temi.adeyemi'), findsNWidgets(3));
    expect(find.text('Send Quote'), findsOneWidget); // requested #APR-1031
  });

  testWidgets('a lapsed payout account raises the persistent C13 KYC '
      'banner over the designer book (canvas 205:6614)', (tester) async {
    final earnings = EarningsRepositoryFake(
      viewer: 'iyabo.asooke',
      resolveDelay: Duration.zero,
    );
    // Pre-pump arrangement loads seed assets — real async, so it must
    // run outside the FakeAsync test zone.
    await tester.runAsync(
      () => earnings.attachPayoutAccount('058', '9999999999'),
    );
    await bootToOrders(
      tester,
      orderRepository: OrderRepositoryFake(viewer: 'iyabo.asooke'),
      earningsRepository: earnings,
    );

    expect(
      find.text(
        'Your payout details lapsed — re-verify to keep '
        'receiving payments.',
      ),
      findsOneWidget,
    );
    expect(find.text('Re-Verify'), findsOneWidget);
  });

  testWidgets('a paused designer sees the paused banner over the designer '
      'book, and an unpaused one does not', (tester) async {
    await bootToOrders(
      tester,
      orderRepository: OrderRepositoryFake(viewer: 'iyabo.asooke'),
      earningsRepository: EarningsRepositoryFake(
        viewer: 'iyabo.asooke',
        pausedAt: DateTime.utc(2026, 12, 1, 9),
      ),
    );

    expect(find.text('Your posts are paused'), findsOneWidget);
    expect(find.textContaining('new requests are on hold'), findsOneWidget);
  });

  testWidgets('no paused banner without a pause', (tester) async {
    await bootToOrders(
      tester,
      orderRepository: OrderRepositoryFake(viewer: 'iyabo.asooke'),
      earningsRepository: EarningsRepositoryFake(viewer: 'iyabo.asooke'),
    );

    expect(find.text('Your posts are paused'), findsNothing);
  });

  testWidgets('an empty order book renders the orders empty state', (
    tester,
  ) async {
    await bootToOrders(
      tester,
      orderRepository: OrderRepositoryFake(bundle: _EmptyAssetBundle()),
    );

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('No orders yet'), findsOneWidget);
    expect(find.text('Browse Designers'), findsOneWidget);
  });
  testWidgets('MI-16 (D22): visiting the Orders tab clears the '
      'order-kind badge; social unreads survive for C10', (tester) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final notifications = NotificationRepositoryFake();
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      notificationRepository: notifications,
    );

    // Seed: one unread order-kind row → the Home header's Messages button
    // carries the dot.
    expect(find.bySemanticsLabel('Messages, unread'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    expect(await container.read(ordersTabBadgeProvider.future), 1);
    expect(await notifications.unreadOrderCount(), 1);

    // The VISIT clears it (web DashboardShell parity) — no trip through
    // C10 required. Orders lives inside the You branch now.
    routerOf(tester).go(const OrdersRoute().location);
    await tester.pumpAndSettle();

    expect(await container.read(ordersTabBadgeProvider.future), 0);
    expect(await notifications.unreadOrderCount(), 0);

    // Only order kinds flipped — the social unreads still tint C10.
    final rows = await notifications.notifications();
    expect(rows.where((row) => row.unread).length, 2);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToOrders(tester);
    await expectContentClearOfTopInsets(tester);
  });
}

/// Simulates a prod bundle: every seed lookup is a missing asset.
class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}
