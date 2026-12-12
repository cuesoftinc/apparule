import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/reduced_motion.dart';

class _RefusedOrders extends OrderRepositoryFake {
  _RefusedOrders(this.error);

  final Error error;

  @override
  Future<Order> order(String id) async => throw error;
}

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

/// An order the API cannot find is the not-found state with a way back, as on
/// web; an order the viewer may not read keeps its own copy.
void main() {
  Future<void> open(WidgetTester tester, Error error) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: _RefusedOrders(error),
    );
    routerOf(tester).go(const OrderDetailRoute(id: 'missing').location);
    await tester.pumpAndSettle();
  }

  testWidgets('a 404 says the order is not available and offers the way back', (
    tester,
  ) async {
    await open(tester, NotFoundError('missing'));
    const kind = EmptyStateKind.orderNotFound;
    expect(find.text(kind.title(_en)), findsOneWidget);
    expect(find.text(kind.body(_en)), findsOneWidget);
    expect(find.text(kind.cta(_en)!), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    await tester.tap(find.text(kind.cta(_en)!));
    await tester.pumpAndSettle();
    expect(find.text(kind.title(_en)), findsNothing);
  });

  testWidgets('a 403 keeps the no-access copy', (tester) async {
    await open(tester, NoAccessError('no'));
    const kind = EmptyStateKind.orderUnavailable;
    expect(find.text(kind.title(_en)), findsOneWidget);
    expect(find.text(EmptyStateKind.orderNotFound.title(_en)), findsNothing);
  });
}
