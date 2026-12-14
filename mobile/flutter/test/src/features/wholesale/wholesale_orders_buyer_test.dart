import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/icon_action.dart';
import '../../../helpers/no_share_sheet.dart';
import '../../../helpers/pump_app.dart';

/// A router the screens push into, so a tap has somewhere to go.
Widget _routed(Widget screen) => InheritedGoRouter(
  goRouter: GoRouter(
    routes: <RouteBase>[GoRoute(path: '/', builder: (_, _) => screen)],
  ),
  child: screen,
);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 2400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

WholesaleRepository _repo(WidgetTester tester, Type screen) =>
    ProviderScope.containerOf(
      tester.element(find.byType(screen)),
    ).read(wholesaleRepositoryProvider);

Future<void> _collection(
  WidgetTester tester, {
  ViewerPersona persona = ViewerPersona.buyer,
}) async {
  _phone(tester);
  await tester.pumpApp(
    _routed(const WholesaleScreen(username: 'adaora')),
    viewerPersona: persona,
  );
  await tester.pumpAndSettle();
}

Future<void> _add(WidgetTester tester, String size, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.tap(find.bySemanticsLabel('Add one in size $size'));
    await tester.pump();
  }
}

void main() {
  useNoShareSheet();
  final price = formatMoney(4500000, currency: 'NGN');

  testWidgets('sizes and quantities build a running summary', (tester) async {
    await _collection(tester);
    expect(find.text('Pick sizes and quantities to build an order'), findsOne);
    await _add(tester, 'M', 2);
    await _add(tester, 'S');
    expect(find.text('3 pieces'), findsOneWidget);
    expect(
      find.text('Total: ${formatMoney(13500000, currency: 'NGN')}'),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsLabel('Remove one in size S'));
    await tester.pump();
    expect(find.text('2 pieces'), findsOneWidget);
    expect(price, isNotEmpty);
  });

  testWidgets('a look under its minimum blocks Send Order and says why', (
    tester,
  ) async {
    await _collection(tester);
    await _add(tester, 'M');
    expect(
      find.text('Ivory mermaid gown needs at least 3 pieces'),
      findsOneWidget,
    );
    final send = find.widgetWithText(Button, 'Send Order');
    await tester.ensureVisible(send);
    expect(tester.widget<Button>(send).onPressed, isNull);
    await _add(tester, 'L', 2);
    expect(find.textContaining('needs at least'), findsNothing);
    expect(tester.widget<Button>(send).onPressed, isNotNull);
  });

  testWidgets('Send Order places the order with every size', (tester) async {
    await _collection(tester);
    await _add(tester, 'M', 2);
    await _add(tester, 'S');
    await tester.enterText(find.byType(EditableText).last, 'Pack by size');
    final send = find.widgetWithText(Button, 'Send Order');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();

    final orders = (await _repo(tester, WholesaleScreen).ordersPage()).items;
    final placed = orders.firstWhere((o) => !o.asDesigner);
    expect(placed.state, OrderState.requested);
    expect(placed.note, 'Pack by size');
    expect(placed.totalUnits, 3);
    expect(placed.totalMinor, 13500000);
    expect(
      <String>[for (final l in placed.lines) '${l.sizeLabel}:${l.quantity}'],
      <String>['M:2', 'S:1'],
    );
    expect(find.text('Order sent'), findsOneWidget);
    // The picker starts again.
    expect(find.text('Pick sizes and quantities to build an order'), findsOne);
  });

  testWidgets('a refusal from the server shows its numbers', (tester) async {
    await _collection(tester);
    await _add(tester, 'M', 3);
    (_repo(tester, WholesaleScreen) as dynamic).failNext = BelowMinimumFailure(
      'The order is under the minimum',
      minOrderUnits: 12,
      totalUnits: 3,
    );
    final send = find.widgetWithText(Button, 'Send Order');
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(
      find.text('The order has 3 pieces; the designer’s minimum is 12'),
      findsOneWidget,
    );
    expect(find.text('Order sent'), findsNothing);
  });

  testWidgets('Request Sample asks for one look in a size', (tester) async {
    await _collection(tester);
    final ask = find.widgetWithText(Button, 'Request Sample');
    await tester.ensureVisible(ask);
    await tester.tap(ask);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppChip, 'L'));
    await tester.pump();
    await tester.enterText(find.byType(EditableText).last, 'For the window');
    await tester.tap(find.widgetWithText(Button, 'Request Sample').last);
    await tester.pumpAndSettle();

    final samples = (await _repo(tester, WholesaleScreen).samplesPage()).items;
    final made = samples.firstWhere((s) => !s.asDesigner);
    expect(made.sizeLabel, 'L');
    expect(made.note, 'For the window');
    expect(made.postId, 'look-1');
    expect(find.text('Sample requested'), findsOneWidget);
  });

  testWidgets('an unverified buyer sees prices locked and no order controls', (
    tester,
  ) async {
    await _collection(tester);
    // A new store name drops the badge.
    await _repo(
      tester,
      WholesaleScreen,
    ).saveProfile(const BuyerProfile(storeName: 'Another Store'));
    ProviderScope.containerOf(
      tester.element(find.byType(WholesaleScreen)),
    ).invalidate(wholesaleCollectionProvider);
    await tester.pumpAndSettle();
    expect(
      find.text('Prices show once your buyer account is verified'),
      findsOne,
    );
    expect(find.widgetWithText(Button, 'Send Order'), findsNothing);
    expect(find.widgetWithText(Button, 'Request Sample'), findsNothing);
    expect(iconAction('Export Line Sheet'), findsNothing);
  });

  testWidgets('Export Line Sheet fetches the CSV and hands it over', (
    tester,
  ) async {
    await _collection(tester);
    String? copied;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            copied = '${args['text']}';
          }
          return null;
        });
    final export = iconAction('Export Line Sheet');
    await tester.ensureVisible(export);
    await tester.tap(export);
    await tester.pumpAndSettle();
    expect(
      copied,
      startsWith('Look,Caption,Wholesale Price,Currency,Minimum Units\n'),
    );
    expect(copied, contains('Ivory mermaid gown'));
    expect(find.text('Line sheet copied'), findsOneWidget);
  });

  testWidgets('the buyer cancels an order before the designer accepts it', (
    tester,
  ) async {
    await _collection(tester);
    final repo = _repo(tester, WholesaleScreen);
    final placed = await repo.placeOrder(
      'adaora',
      lines: const <OrderDraftLine>[
        OrderDraftLine(postId: 'look-1', sizeLabel: 'M', quantity: 3),
      ],
    );
    await tester.pumpApp(
      _routed(WholesaleOrderScreen(id: placed.id)),
      viewerPersona: ViewerPersona.buyer,
    );
    await tester.pumpAndSettle();
    expect(find.text('Cancel Order'), findsOneWidget);
    expect(find.text('Accept Order'), findsNothing);
    expect(find.text('Decline Order'), findsNothing);
  });

  testWidgets('Orders and Samples lists the buyer’s own orders', (
    tester,
  ) async {
    await _collection(tester);
    final repo = _repo(tester, WholesaleScreen);
    await repo.placeOrder(
      'adaora',
      lines: const <OrderDraftLine>[
        OrderDraftLine(postId: 'look-1', sizeLabel: 'M', quantity: 3),
      ],
    );
    await tester.pumpApp(
      _routed(const WholesaleOrdersScreen()),
      viewerPersona: ViewerPersona.buyer,
    );
    await tester.pumpAndSettle();
    expect(find.text('Orders and Samples'), findsWidgets);
    expect(find.text('Adaora Studio'), findsOneWidget);
    expect(find.text('Requested'), findsWidgets);
  });
}
