import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/sample_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

Widget _routed(Widget screen) => InheritedGoRouter(
  goRouter: GoRouter(
    routes: <RouteBase>[GoRoute(path: '/', builder: (_, _) => screen)],
  ),
  child: screen,
);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 2000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

WholesaleRepository _repo(WidgetTester tester, Type screen) =>
    ProviderScope.containerOf(
      tester.element(find.byType(screen)),
    ).read(wholesaleRepositoryProvider);

Future<void> _order(WidgetTester tester) async {
  _phone(tester);
  await tester.pumpApp(_routed(const WholesaleOrderScreen(id: 'ord-in-1')));
  await tester.pumpAndSettle();
}

Future<void> _sample(WidgetTester tester) async {
  _phone(tester);
  await tester.pumpApp(_routed(const SampleRequestScreen(id: 'smp-in-1')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('incoming orders list the store, pieces and total', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpApp(_routed(const WholesaleOrdersScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Maison Nova Boutique'), findsOneWidget);
    expect(
      find.text('5 pieces · ${formatMoney(22500000, currency: 'NGN')}'),
      findsOneWidget,
    );
    expect(find.text('Requested'), findsOneWidget);
  });

  testWidgets('the Samples tab lists incoming requests', (tester) async {
    _phone(tester);
    await tester.pumpApp(_routed(const WholesaleOrdersScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Samples'));
    await tester.pumpAndSettle();
    expect(find.text('Ivory mermaid gown'), findsOneWidget);
    expect(find.textContaining('Maison Nova Boutique'), findsOneWidget);
  });

  testWidgets('the designer sees the lines and the buyer note', (tester) async {
    await _order(tester);
    expect(
      find.text('Buyer’s note: Please pack the sizes separately'),
      findsOne,
    );
    expect(find.text('Accept Order'), findsOneWidget);
    expect(find.text('Decline Order'), findsOneWidget);
    expect(find.text('Cancel Order'), findsNothing);
    expect(find.text('Mark Fulfilled'), findsNothing);
  });

  testWidgets('Accept confirms or adjusts each price and sets a lead time', (
    tester,
  ) async {
    await _order(tester);
    await tester.tap(find.widgetWithText(Button, 'Accept Order'));
    await tester.pumpAndSettle();
    // Two price fields, then lead time and note.
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), '4000.00');
    await tester.enterText(fields.at(2), '21');
    await tester.enterText(fields.at(3), 'Ready before Easter');
    await tester.tap(find.widgetWithText(Button, 'Accept Order').last);
    await tester.pumpAndSettle();

    final order = await _repo(tester, WholesaleOrderScreen).order('ord-in-1');
    expect(order.state, OrderState.accepted);
    expect(order.leadTimeDays, 21);
    expect(order.decisionNote, 'Ready before Easter');
    expect(order.lines[0].acceptedUnitPriceMinor, 400000);
    expect(order.lines[1].acceptedUnitPriceMinor, 4500000);
    // 3 x 4,000.00 and 2 x 45,000.00.
    expect(order.totalMinor, 3 * 400000 + 2 * 4500000);
    expect(find.text('Order accepted'), findsOneWidget);
    expect(find.text('Mark Fulfilled'), findsOneWidget);
    expect(find.text('Accept Order'), findsNothing);
  });

  testWidgets('a price of zero is refused and nothing is sent', (tester) async {
    await _order(tester);
    await tester.tap(find.widgetWithText(Button, 'Accept Order'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).at(0), '0');
    await tester.tap(find.widgetWithText(Button, 'Accept Order').last);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Enter a price above zero for every line and a lead time in whole days',
      ),
      findsOneWidget,
    );
    final order = await _repo(tester, WholesaleOrderScreen).order('ord-in-1');
    expect(order.state, OrderState.requested);
  });

  testWidgets('Decline needs a reason for the buyer', (tester) async {
    await _order(tester);
    await tester.tap(find.widgetWithText(Button, 'Decline Order'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(Button, 'Decline Order').last;
    expect(tester.widget<Button>(send).onPressed, isNull);
    await tester.enterText(find.byType(EditableText), 'Out of that fabric');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    final order = await _repo(tester, WholesaleOrderScreen).order('ord-in-1');
    expect(order.state, OrderState.declined);
    expect(order.decisionNote, 'Out of that fabric');
    expect(find.text('Order declined'), findsOneWidget);
  });

  testWidgets('an accepted order is marked fulfilled', (tester) async {
    await _order(tester);
    await _repo(tester, WholesaleOrderScreen).acceptOrder('ord-in-1');
    ProviderScope.containerOf(
      tester.element(find.byType(WholesaleOrderScreen)),
    ).invalidate(wholesaleOrderProvider);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Mark Fulfilled'));
    await tester.pumpAndSettle();
    final order = await _repo(tester, WholesaleOrderScreen).order('ord-in-1');
    expect(order.state, OrderState.fulfilled);
    expect(find.text('Mark Fulfilled'), findsNothing);
  });

  testWidgets('an order the buyer cancelled first says so, not a failure', (
    tester,
  ) async {
    await _order(tester);
    (_repo(tester, WholesaleOrderScreen) as dynamic).failNext = ApiFailure(
      'Wrong state',
      status: 409,
      code: 'order_state',
    );
    await tester.tap(find.widgetWithText(Button, 'Accept Order'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Accept Order').last);
    await tester.pumpAndSettle();
    expect(
      find.text('The other side already updated this one'),
      findsOneWidget,
    );
  });

  testWidgets('a sample is approved, then marked shipped with tracking', (
    tester,
  ) async {
    await _sample(tester);
    await tester.tap(find.widgetWithText(Button, 'Approve Sample'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Approve Sample').last);
    await tester.pumpAndSettle();
    final repo = _repo(tester, SampleRequestScreen);
    expect((await repo.sample('smp-in-1')).state, SampleState.approved);
    expect(find.text('Sample approved'), findsOneWidget);

    await tester.tap(find.widgetWithText(Button, 'Mark Shipped'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'DHL 12345');
    await tester.tap(find.widgetWithText(Button, 'Mark Shipped').last);
    await tester.pumpAndSettle();
    final shipped = await repo.sample('smp-in-1');
    expect(shipped.state, SampleState.shipped);
    expect(shipped.decisionNote, 'DHL 12345');
    expect(find.text('Sample marked shipped'), findsOneWidget);
  });

  testWidgets('a sample decline needs a reason', (tester) async {
    await _sample(tester);
    await tester.tap(find.widgetWithText(Button, 'Decline Sample'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(Button, 'Decline Sample').last;
    expect(tester.widget<Button>(send).onPressed, isNull);
    await tester.enterText(find.byType(EditableText), 'No stock in S');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    final sample = await _repo(tester, SampleRequestScreen).sample('smp-in-1');
    expect(sample.state, SampleState.declined);
    expect(sample.decisionNote, 'No stock in S');
  });
}
