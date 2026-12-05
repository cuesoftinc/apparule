import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/reduced_motion.dart';
import '../../../../helpers/seed_override_bundle.dart';

/// C60 on the orders list: amounts in two currencies that share a symbol
/// read US$ and CA$; one dollar currency keeps a bare $.
void main() {
  Future<void> bootWith(
    WidgetTester tester,
    Map<String, (String currency, int cents)> byStatus,
  ) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final bundle =
        SeedOverrideBundle(<String, void Function(Map<String, dynamic>)>{
          'assets/seed/dev/orders.json': (seed) {
            for (final order
                in (seed['orders'] as List).cast<Map<String, dynamic>>()) {
              final change = byStatus[order['status']];
              if (change == null) continue;
              order['currency'] = change.$1;
              order['quote_cents'] = change.$2;
            }
          },
        });
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      orderRepository: OrderRepositoryFake(bundle: bundle),
    );
    routerOf(tester).go(const OrdersRoute().location);
    await tester.pumpAndSettle();
  }

  testWidgets(r'a USD and a CAD order on one list read US$ and CA$', (
    tester,
  ) async {
    await bootWith(tester, <String, (String, int)>{
      'quoted': ('USD', 8500),
      'paid': ('CAD', 12000),
    });

    expect(find.text(r'US$85'), findsOneWidget);
    expect(find.text(r'CA$120'), findsOneWidget);
    expect(find.text(r'Pay US$85'), findsOneWidget);
    expect(find.text(r'$85'), findsNothing);
  });

  testWidgets(r'one dollar currency keeps a bare $', (tester) async {
    await bootWith(tester, <String, (String, int)>{
      'quoted': ('USD', 8500),
      'paid': ('GBP', 12000),
    });

    expect(find.text(r'$85'), findsOneWidget);
    expect(find.text('£120'), findsOneWidget);
    expect(find.text(r'Pay $85'), findsOneWidget);
    expect(find.text(r'US$85'), findsNothing);
  });
}
