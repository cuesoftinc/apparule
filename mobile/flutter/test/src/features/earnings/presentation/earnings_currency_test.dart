import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import '../../../../helpers/seed_override_bundle.dart';

/// C60 on the earnings screen: a ledger in USD and CAD reads US$ and CA$ on
/// the cards and the rows; one dollar currency keeps a bare $.
void main() {
  Future<void> pump(WidgetTester tester, List<String?> entryCurrencies) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final bundle = SeedOverrideBundle(
      <String, void Function(Map<String, dynamic>)>{
        'assets/seed/dev/me.json': (_) {},
        'assets/seed/dev/designers.json': (_) {},
        'assets/seed/dev/earnings.json': (seed) {
          final amara = (seed['designers'] as Map)['amara.designs'] as Map;
          amara['currency'] = 'USD';
          final rows = (amara['transactions'] as List)
              .cast<Map<String, dynamic>>();
          for (var i = 0; i < rows.length && i < entryCurrencies.length; i++) {
            rows[i]['currency'] = entryCurrencies[i];
            rows[i]['amount_cents'] = 8500;
          }
        },
      },
    );
    await tester.pumpApp(
      const EarningsScreen(),
      earningsRepository: EarningsRepositoryFake(
        viewer: 'amara.designs',
        bundle: bundle,
        resolveDelay: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(r'a USD and a CAD entry read US$ and CA$ everywhere', (
    tester,
  ) async {
    await pump(tester, <String?>['USD', 'CAD']);

    expect(find.textContaining(r'CA$85'), findsOneWidget);
    expect(find.textContaining(r'US$85'), findsOneWidget);
    expect(find.textContaining(r'US$82,500'), findsOneWidget);
  });

  testWidgets(r'one dollar currency keeps a bare $', (tester) async {
    await pump(tester, <String?>['USD', 'GBP']);

    expect(find.textContaining('£85'), findsOneWidget);
    expect(find.textContaining(r'$85'), findsOneWidget);
    expect(find.textContaining(r'US$'), findsNothing);
    expect(find.textContaining(r'$82,500'), findsOneWidget);
  });
}
