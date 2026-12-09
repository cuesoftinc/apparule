import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/earnings.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

/// The same fake, with the earnings of a designer whose money is frozen by a
/// dispute (R48).
class _Frozen extends EarningsRepositoryFake {
  _Frozen({required this.frozen, required this.rows});

  final int frozen;
  final List<EarningsEntry> rows;

  @override
  Future<Earnings> earnings() async => Earnings(
    availableCents: 1_000_000,
    pendingCents: 2_000_000,
    frozenCents: frozen,
    currency: 'NGN',
    transactions: rows,
  );
}

void main() {
  Future<void> pump(WidgetTester tester, EarningsRepositoryFake repo) async {
    tester.view.physicalSize = const Size(390, 2200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(const EarningsScreen(), earningsRepository: repo);
    await tester.pumpAndSettle();
  }

  testWidgets('money frozen by a dispute is named under the cards', (
    tester,
  ) async {
    await pump(
      tester,
      _Frozen(
        frozen: 4_050_000,
        rows: <EarningsEntry>[
          EarningsEntry(
            id: 'z',
            kind: EarningsEntryKind.escrowFrozen,
            amountCents: 4_050_000,
            createdAt: DateTime(2026, 12, 1),
            currency: 'NGN',
            orderNumber: '#APR-1042',
            held: true,
          ),
          EarningsEntry(
            id: 'r',
            kind: EarningsEntryKind.refund,
            amountCents: -300_000,
            createdAt: DateTime(2026, 12, 2),
            currency: 'NGN',
            orderNumber: '#APR-1058',
          ),
        ],
      ),
    );
    expect(
      find.text('₦40,500 is frozen while support settles a dispute.'),
      findsOneWidget,
    );
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.textContaining('Frozen During a Dispute'), findsOneWidget);
    expect(find.textContaining('Refund to the Shopper'), findsOneWidget);
  });

  testWidgets('no frozen money, no frozen note', (tester) async {
    await pump(tester, _Frozen(frozen: 0, rows: const <EarningsEntry>[]));
    expect(find.textContaining('is frozen while support'), findsNothing);
  });
}
