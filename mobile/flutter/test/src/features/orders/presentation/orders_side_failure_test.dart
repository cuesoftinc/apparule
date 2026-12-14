import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/reduced_motion.dart';

/// The seeded customer whose sides fail on demand with the API's 500.
class _SideFailing extends OrderRepositoryFake {
  final Set<OrderRole> failing = <OrderRole>{OrderRole.designer};
  int designerReads = 0;

  @override
  Future<PagedPage<Order>> ordersPage(OrderRole role, {String? cursor}) {
    if (role == OrderRole.designer) designerReads++;
    if (failing.contains(role)) {
      final request = RequestOptions(path: '/api/v1/requests');
      throw DioException(
        requestOptions: request,
        response: Response<Object?>(requestOptions: request, statusCode: 500),
        type: DioExceptionType.badResponse,
      );
    }
    return super.ordersPage(role, cursor: cursor);
  }
}

/// N222 first load: the customer and designer lists load independently. A
/// designer side that answers 500 leaves the customer list showing with an
/// inline error and Retry; only both failing is the list's error.
void main() {
  const designerFailed = 'Couldn’t load your orders as a designer.';

  Future<void> boot(WidgetTester tester, Size size, _SideFailing orders) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: orders,
    );
    routerOf(tester).go(const OrdersRoute().location);
    await tester.pumpAndSettle();
  }

  Finder banner(String message) => find.descendant(
    of: find.byType(AppBanner),
    matching: find.text(message),
  );

  for (final (name, size) in <(String, Size)>[
    ('phone', const Size(390, 2600)),
    ('iPad', const Size(1366, 1024)),
  ]) {
    testWidgets('$name: a designer 500 keeps the customer list, with an '
        'inline Retry that recovers', (tester) async {
      final orders = _SideFailing();
      await boot(tester, size, orders);

      // The customer list shows (#APR-1033, quoted).
      expect(find.textContaining('Designer · maisonadaora'), findsWidgets);
      expect(find.text('Couldn’t load your orders'), findsNothing);
      expect(banner(designerFailed), findsOneWidget);
      final retry = find.descendant(
        of: find.byType(AppBanner),
        matching: find.text('Retry'),
      );
      expect(retry, findsOneWidget);

      orders.failing.clear();
      final reads = orders.designerReads;
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(orders.designerReads, greaterThan(reads));
      expect(banner(designerFailed), findsNothing);
      expect(find.textContaining('Designer · maisonadaora'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('both sides failing is the list error state', (tester) async {
    final orders = _SideFailing()..failing.add(OrderRole.customer);
    await boot(tester, const Size(390, 2600), orders);

    expect(find.text('We couldn’t load this. Try again.'), findsOneWidget);
    expect(banner(designerFailed), findsNothing);
  });
}
