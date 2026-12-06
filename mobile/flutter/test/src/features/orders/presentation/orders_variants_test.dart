import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/button_state.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/reduced_motion.dart';
import '../../../../helpers/screen_variants.dart';

/// The orders area in the four Figma page variants (iOS and Android, Light
/// and Dark): the list, the detail with its sheets, and the request stepper.
void main() {
  void phone(WidgetTester tester) {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pump(
    WidgetTester tester,
    Widget screen,
    ScreenVariant variant, {
    OrderRepositoryFake? orders,
  }) async {
    phone(tester);
    await tester.pumpApp(
      reducedMotion: true,
      onPlatform(variant.platform, screen),
      themeMode: variant.mode,
      orderRepository: orders ?? OrderRepositoryFake(),
    );
    await tester.pumpAndSettle();
  }

  bool isIos(ScreenVariant variant) => variant.platform == TargetPlatform.iOS;

  for (final variant in screenVariants) {
    group(variant.name, () {
      testWidgets('orders list: large title, no back, cards and actions', (
        tester,
      ) async {
        await pump(tester, const OrdersScreen(), variant);

        expect(find.text('Orders'), findsOneWidget);
        // A tab root: neither platform draws a back control.
        expect(find.byIcon(AppIcons.chevronLeft), findsNothing);
        expect(find.byIcon(AppIcons.arrowBack), findsNothing);
        expect(find.text('Pay ₦40,000'), findsOneWidget);
        expect(find.text('Confirm Delivery'), findsOneWidget);
        // Customer-only seed: no role switch.
        expect(find.byType(AppSegmentedControl<OrderRole>), findsNothing);
        expectCleanFrame(tester);
      });

      testWidgets('orders list: the designer role switch is the segmented '
          'control', (tester) async {
        await pump(
          tester,
          const OrdersScreen(),
          variant,
          orders: OrderRepositoryFake(viewer: 'iyabo.asooke'),
        );

        expect(find.byType(AppSegmentedControl<OrderRole>), findsOneWidget);
        await tester.tap(find.text('As Designer'));
        await tester.pumpAndSettle();
        expect(find.text('Send Quote'), findsOneWidget);
        expectCleanFrame(tester);
      });

      testWidgets('order detail: header, timeline, snapshot and composer', (
        tester,
      ) async {
        await pump(
          tester,
          const OrderDetailScreen(orderId: 'req-apr-1042'),
          variant,
        );

        expect(
          find.byIcon(
            isIos(variant) ? AppIcons.chevronLeft : AppIcons.arrowBack,
          ),
          findsOneWidget,
        );
        expect(find.text('Measurement Snapshot'), findsOneWidget);
        expect(find.text('Something Wrong?'), findsOneWidget);
        expect(find.byType(AppTextField), findsOneWidget);
        expect(find.bySemanticsLabel('Send message'), findsOneWidget);
        expectCleanFrame(tester);
      });

      testWidgets('order detail: the dispute sheet opens on the designed '
          'select and arms only after a pick', (tester) async {
        await pump(
          tester,
          const OrderDetailScreen(orderId: 'req-apr-1042'),
          variant,
        );

        await tester.tap(find.text('Something Wrong?'));
        await tester.pumpAndSettle();
        expect(find.byType(AppSelectField), findsOneWidget);
        expect(
          buttonEnabled(tester, 'Open Dispute', within: find.byType(Sheet)),
          isFalse,
        );

        await tester.tap(find.text('What went wrong?'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Never arrived').last);
        await tester.pumpAndSettle();
        expect(
          buttonEnabled(tester, 'Open Dispute', within: find.byType(Sheet)),
          isTrue,
        );
        expectCleanFrame(tester);
      });

      testWidgets('request stepper: indicator, snapshot, details, review', (
        tester,
      ) async {
        await pump(
          tester,
          const RequestStepperScreen(postId: 'post-adaora-ivory-mermaid'),
          variant,
        );

        expect(find.byType(AppStepIndicator), findsOneWidget);
        expect(find.text('New Request · 1 of 3'), findsOneWidget);
        expect(find.text('Pick a Measurement Snapshot'), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('New Request · 2 of 3'), findsOneWidget);
        // The need-by date is the designed select, never a native picker.
        expect(find.byType(AppSelectField), findsOneWidget);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        expect(find.text('Review Your Request'), findsOneWidget);
        expect(find.text('Submit Request'), findsOneWidget);
        expectCleanFrame(tester);
      });
    });
  }

  testWidgets('orders list: loading mirrors the cards, then the error offers '
      'a retry that reloads', (tester) async {
    final orders = _FailingOrders();
    phone(tester);
    await tester.pumpApp(
      reducedMotion: true,
      const OrdersScreen(),
      orderRepository: orders,
    );
    // First frame: bones where the cards will be.
    expect(find.byType(Skeleton), findsWidgets);
    // Riverpod retries a failed load with backoff before the error shows.
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();

    expect(find.text('We couldn’t load this. Try again.'), findsOneWidget);
    expect(find.byType(Skeleton), findsNothing);
    final calls = orders.calls;

    orders.healthy = true;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(orders.calls, greaterThan(calls));
    expect(find.text('Pay ₦40,000'), findsOneWidget);
  });

  testWidgets('order detail: the send control is a pressable icon button', (
    tester,
  ) async {
    await pump(
      tester,
      const OrderDetailScreen(orderId: 'req-apr-1042'),
      screenVariants.first,
    );
    expect(find.byType(AppIconButton), findsWidgets);
    expect(find.byType(Button), findsWidgets);
  });
}

/// An order repository that fails until [healthy] flips.
class _FailingOrders extends OrderRepositoryFake {
  bool healthy = false;
  int calls = 0;

  @override
  Future<List<Order>> orders() {
    calls++;
    if (!healthy) return Future<List<Order>>.error(Exception('server 500'));
    return super.orders();
  }
}
