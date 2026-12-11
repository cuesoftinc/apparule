import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/features/orders/presentation/pad/request_pad.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'adaptive_helpers.dart';
import 'adaptive_orders_cases.dart';

const Size _portrait = Size(744, 1133);
const Size _landscape = Size(1133, 744);
const Size _tall = Size(834, 1194);
const List<Size> _windows = <Size>[_portrait, _landscape, _tall];

String _name(Size size) => '${size.width.toInt()}x${size.height.toInt()}';

bool _expanded(Size size) => size.width >= 840;

Finder _scroller() => find.byType(Scrollable).first;

void main() {
  for (final size in _windows) {
    group('iPad orders at ${_name(size)}', () {
      for (final c in ordersCases) {
        testWidgets('${c.code} ${c.name} Light', (tester) async {
          await c.open(tester, size);
          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsWidgets);
        });
      }

      testWidgets('the list sits beside an order, or in columns across', (
        tester,
      ) async {
        await bootOrders(tester, size, '/orders');
        final first = tester.getRect(find.byType(PadOrderCard).first);
        if (_expanded(size)) {
          final list = listPaneWidth(
            panesWidth(size.width),
            share: kOrdersListShare,
            max: kOrdersListPane,
          );
          expect(first.left, AdaptiveMetrics.splitStart + kPadInset);
          expect(first.width, list - 2 * kPadInset);
          expect(find.byType(OrderDetailPad), findsOneWidget);
          final detail = tester.getRect(find.byType(PadOrderLook));
          expect(detail.left, AdaptiveMetrics.splitStart + list + kPadInset);
        } else {
          // Too narrow for the list beside an order: two columns of cards
          // across the region right of the docked rail (C84).
          expect(find.byType(OrderDetailPad), findsNothing);
          const left = AdaptiveMetrics.railClearAndroid;
          final region = size.width - left;
          expect(first.left, left + kPadInset);
          expect(
            first.width,
            (region - 2 * kPadInset - AppLayoutTokens.itemGap) / 2,
          );
          final second = tester.getRect(find.byType(PadOrderCard).at(1));
          expect(second.top, first.top);
          expect(second.right, size.width - kPadInset);
        }
      });

      testWidgets('dragging, flinging and scrolling the list to the end and '
          'back', (tester) async {
        await bootOrders(tester, size, '/orders', orders: ManyOrders());
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byType(OrdersPadList),
                    matching: find.byType(Scrollable),
                  )
                  .last,
            )
            .position;
        final area = tester.getRect(find.byType(PadOrderCard).first);
        await tester.dragFrom(area.center, const Offset(0, -240));
        await tester.pump();
        expect(position.pixels, greaterThan(0));
        for (
          var i = 0;
          i < 8 && position.pixels < position.maxScrollExtent;
          i++
        ) {
          await tester.flingFrom(area.center, const Offset(0, -1200), 2400);
          await settle(tester);
        }
        expect(position.pixels, position.maxScrollExtent);
        for (var i = 0; i < 8 && position.pixels > 0; i++) {
          await tester.flingFrom(area.center, const Offset(0, 1600), 3000);
          await settle(tester);
        }
        expect(position.pixels, 0);
        await tester.scrollUntilVisible(
          find.text('Pay ₦40,000').evaluate().isEmpty
              ? find.byType(PadOrderCard).last
              : find.text('Pay ₦40,000'),
          300,
          scrollable: find
              .descendant(
                of: find.byType(OrdersPadList),
                matching: find.byType(Scrollable),
              )
              .last,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('the filter chips narrow the list and All brings it back', (
        tester,
      ) async {
        await bootOrders(tester, size, '/orders');
        int cards() => find.byType(PadOrderCard).evaluate().length;
        final all = cards();
        await tester.tap(find.widgetWithText(AppChip, 'Completed'));
        await settle(tester);
        final list = find.byType(OrdersPadList);
        Finder inList(String text) =>
            find.descendant(of: list, matching: find.text(text));
        expect(inList('Delivered'), findsWidgets);
        expect(inList('Quoted'), findsNothing);
        await tester.tap(find.widgetWithText(AppChip, 'In Progress'));
        await settle(tester);
        expect(inList('Delivered'), findsNothing);
        expect(inList('Quoted'), findsWidgets);
        await tester.fling(
          find.byType(AppChip).first,
          const Offset(-300, 0),
          1200,
        );
        await settle(tester);
        await tester.tap(find.widgetWithText(AppChip, 'All'));
        await settle(tester);
        expect(cards(), all);
      });

      testWidgets('a card opens its order and Back returns', (tester) async {
        await bootOrders(tester, size, '/orders');
        await tester.tap(find.byType(PadOrderCard).at(1));
        await settle(tester);
        if (_expanded(size)) {
          expect(find.byType(OrderDetailPad), findsOneWidget);
          expect(find.text('Order APR-1031'), findsOneWidget);
          expect(_selectedCards(tester), <int>[1]);
          await tester.tap(find.byType(PadOrderCard).at(2));
          await settle(tester);
          expect(find.text('Order APR-1018'), findsOneWidget);
          expect(_selectedCards(tester), <int>[2]);
        } else {
          expect(find.text('Order APR-1031'), findsOneWidget);
          expect(find.text('Cancel Request'), findsOneWidget);
          await _back(tester);
          expect(find.byType(PadOrderCard), findsWidgets);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('an order: summary, details, dispute and back', (
        tester,
      ) async {
        final orders = OrderRepositoryFake();
        await bootOrders(
          tester,
          size,
          '/orders/${orderIds['in_progress']}',
          orders: orders,
        );
        await tester.tap(find.byType(PadOrderLook));
        await settle(tester);
        expect(find.text('Measurements'), findsOneWidget);
        // The scan's wire method never reaches the customer.
        expect(find.textContaining('mediapipe'), findsNothing);
        expect(find.textContaining(RegExp(r'· Scan$')), findsOneWidget);
        await tester.drag(_detailsScroller(), const Offset(0, -200));
        await tester.pump();
        await tester.drag(_detailsScroller(), const Offset(0, 200));
        await settle(tester);
        await _back(tester);
        expect(find.text('Progress'), findsOneWidget);
        await tester.ensureVisible(find.text('Something Wrong?'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Something Wrong?'));
        await settle(tester);
        expect(find.text('Open a Dispute'), findsWidgets);
        await _back(tester);
        expect(find.text('Progress'), findsOneWidget);
      });

      testWidgets('an erased measurement copy shows the empty snapshot', (
        tester,
      ) async {
        await bootOrders(
          tester,
          size,
          '/orders/${orderIds['delivered']}',
          orders: ErasedSnapshotOrders(),
        );
        await tester.tap(find.byType(PadOrderLook));
        await settle(tester);
        expect(find.text('Measurements'), findsOneWidget);
        expect(find.text('No measurements'), findsOneWidget);
        expect(
          find.text('This order’s measurement snapshot was deleted.'),
          findsOneWidget,
        );
        expect(find.textContaining('Snapshot ·'), findsNothing);
        expect(find.textContaining('0001'), findsNothing);
      });

      testWidgets('paying a quote moves the order to paid', (tester) async {
        final orders = OrderRepositoryFake();
        await bootOrders(
          tester,
          size,
          '/orders/${orderIds['quoted']}',
          orders: orders,
        );
        await tester.tap(find.text('Pay ₦40,000'));
        await settle(tester);
        expect(find.text('Payment received'), findsOneWidget);
        expect(find.text('Message Designer'), findsOneWidget);
      });

      testWidgets('declining a quote asks in a centred card first', (
        tester,
      ) async {
        await bootOrders(tester, size, '/orders/${orderIds['quoted']}');
        await tester.tap(find.text('Decline Quote'));
        await settle(tester);
        expect(find.byType(Sheet), findsOneWidget);
        final title = tester.getRect(
          find
              .descendant(
                of: find.byType(Sheet),
                matching: find.text('Reject This Quote?'),
              )
              .first,
        );
        expect(title.center.dx, closeTo(size.width / 2, 40));
        expect(title.center.dy, greaterThan(size.height * 0.15));
        expect(title.center.dy, lessThan(size.height * 0.85));
      });

      testWidgets('confirming delivery from the shipped order', (tester) async {
        await bootOrders(tester, size, '/orders/${orderIds['shipped']}');
        await tester.ensureVisible(find.text('Confirm Delivery'));
        await tester.pump();
        await tester.tap(find.text('Confirm Delivery'));
        await settle(tester);
        expect(find.byType(Sheet), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(Sheet),
            matching: find.text('Confirm Delivery'),
          ),
        );
        await settle(tester);
        expect(find.text('Delivered'), findsWidgets);
      });

      testWidgets('Message Designer opens the thread and Back returns', (
        tester,
      ) async {
        await bootOrders(tester, size, '/orders/${orderIds['in_progress']}');
        await tester.tap(find.text('Message Designer'));
        await settle(tester);
        expect(find.text('Message'), findsWidgets);
        expect(find.byType(PadOrderSummary), findsWidgets);
      });

      testWidgets('the thread: sending a message and scrolling it', (
        tester,
      ) async {
        await bootOrders(tester, size, '/messages/order/req-apr-1042');
        await tester.enterText(find.byType(EditableText).last, 'Hello there');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await settle(tester);
        expect(find.text('Hello there'), findsWidgets);
        final scrollable = find.byType(Scrollable).evaluate().isEmpty
            ? null
            : find.byType(Scrollable).last;
        if (scrollable != null) {
          await tester.fling(scrollable, const Offset(0, 300), 1500);
          await settle(tester);
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('request: pick, details, review, submit and view order', (
        tester,
      ) async {
        final orders = OrderRepositoryFake();
        // The sample sessions are dated from now: pin it so the labels hold.
        await bootOrders(
          tester,
          size,
          '/request/$requestPost',
          orders: orders,
          measurements: MeasurementRepositoryFake(
            now: () => DateTime(2026, 12, 6, 12),
          ),
        );
        expect(find.byType(PadSnapshotStep), findsOneWidget);
        await tester.tap(find.text('Oct 9, 2026'));
        await settle(tester);
        await tester.tap(find.text('Continue'));
        await settle(tester);
        expect(find.byType(PadDetailsStep), findsOneWidget);
        await tester.drag(_scroller(), const Offset(0, -300));
        await tester.pump();
        await tester.drag(_scroller(), const Offset(0, 300));
        await settle(tester);
        await tester.scrollUntilVisible(
          find.text('Continue'),
          120,
          scrollable: _scroller(),
        );
        await tester.ensureVisible(find.text('Continue'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Continue'));
        await settle(tester);
        expect(find.byType(PadReviewStep), findsOneWidget);
        await tester.tap(find.text('Snapshot · 9 values'));
        await settle(tester);
        await tester.scrollUntilVisible(
          find.text('Submit Request'),
          120,
          scrollable: _scroller(),
        );
        await tester.tap(find.text('Submit Request'));
        await settle(tester);
        expect(find.text('Request sent'), findsOneWidget);
        await tester.tap(find.text('View Order'));
        await settle(tester);
        expect(find.text('Cancel Request'), findsOneWidget);
      });

      testWidgets('request: Back steps back through the pages', (tester) async {
        await bootOrders(tester, size, '/request/$requestPost');
        await tester.tap(find.text('Continue'));
        await settle(tester);
        expect(find.byType(PadDetailsStep), findsOneWidget);
        await _back(tester);
        expect(find.byType(PadSnapshotStep), findsOneWidget);
      });
    });
  }

  group('iPad orders in Dark', () {
    for (final c in ordersCases) {
      testWidgets('${c.code} ${c.name} Dark', (tester) async {
        await c.open(tester, _portrait, dark: true);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('iPad orders across a rotation', () {
    testWidgets('an open order stays open beside the list and back', (
      tester,
    ) async {
      await bootOrders(tester, _portrait, '/orders/${orderIds['paid']}');
      expect(find.text('Order APR-1036'), findsOneWidget);
      expect(find.byType(PadOrderCard), findsNothing);
      useWindow(tester, _landscape);
      await settle(tester);
      expect(find.text('Order APR-1036'), findsOneWidget);
      expect(find.byType(PadOrderCard), findsWidgets);
      useWindow(tester, _portrait);
      await settle(tester);
      expect(find.text('Order APR-1036'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the unreachable frames: nothing selected on step 1', (
    tester,
  ) async {
    await bootOrders(tester, _portrait, '/request/$requestPost');
    final step = tester.widget<PadSnapshotStep>(find.byType(PadSnapshotStep));
    expect(step.selectedId, isNotNull);
  });
}

/// The indexes of the order cards drawn as the open one.
List<int> _selectedCards(WidgetTester tester) => <int>[
  for (final (i, card)
      in tester.widgetList<PadOrderCard>(find.byType(PadOrderCard)).indexed)
    if (card.selected) i,
];

Finder _detailsScroller() => find
    .descendant(of: find.byType(PadPage), matching: find.byType(Scrollable))
    .first;

Future<void> _back(WidgetTester tester) async {
  final back = find.bySemanticsLabel('Back');
  await tester.tap(back.last);
  await settle(tester);
}
