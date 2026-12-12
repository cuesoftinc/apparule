import 'package:apparule/src/core/data/api_json.dart' show AccountRef;
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/wholesale/data/wholesale_repository_fake.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/inquiries_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/paged_list_checks.dart';
import '../../../helpers/pump_app.dart';

const AccountRef _buyer = AccountRef(
  id: 'acc-b',
  username: 'buyer',
  displayName: 'Buyer',
);
const AccountRef _designer = AccountRef(
  id: 'acc-d',
  username: 'designer',
  displayName: 'Designer',
);

/// 45 inquiries, orders and sample requests, every page read recorded.
class _Wholesale extends WholesaleRepositoryFake {
  _Wholesale(this.probe, this.sampleProbe);

  final PageProbe probe;

  /// The sample list's own, as the Orders tab reads first.
  final PageProbe sampleProbe;

  @override
  Future<PagedPage<Inquiry>> inquiriesPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(<Inquiry>[
      for (var i = 0; i < 45; i++)
        Inquiry(
          id: 'i$i',
          subject: 'Inquiry $i',
          open: true,
          asDesigner: false,
          buyerId: 'acc-b',
          buyerName: 'Buyer',
          storeName: 'Store',
          designerName: 'Designer',
          lastMessage: 'Hello',
          lastMessageAt: DateTime(2026, 12),
        ),
    ], cursor);
  }

  @override
  Future<PagedPage<WholesaleOrder>> ordersPage({
    OrderState? state,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<WholesaleOrder>[
      for (var i = 0; i < 45; i++)
        WholesaleOrder(
          id: 'o$i',
          state: OrderState.requested,
          asDesigner: true,
          buyer: _buyer,
          designer: _designer,
          storeName: 'Order $i',
          currency: 'GBP',
          totalUnits: 3,
          totalMinor: 9000,
          lines: const <OrderLine>[],
          createdAt: DateTime(2026, 12),
        ),
    ], cursor);
  }

  @override
  Future<PagedPage<SampleRequest>> samplesPage({
    SampleState? state,
    String? cursor,
  }) async {
    sampleProbe.read(cursor);
    return pageOfList(<SampleRequest>[
      for (var i = 0; i < 45; i++)
        SampleRequest(
          id: 's$i',
          state: SampleState.requested,
          asDesigner: false,
          buyer: _buyer,
          designer: _designer,
          postId: 'p$i',
          sizeLabel: 'M',
          caption: 'Sample $i',
          createdAt: DateTime(2026, 12),
        ),
    ], cursor);
  }
}

Future<PageProbe> _open(
  WidgetTester tester,
  Widget screen, {
  bool samples = false,
}) async {
  final probe = PageProbe();
  final other = PageProbe();
  tester.view
    ..physicalSize = const Size(393, 700)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    wholesaleRepository: samples
        ? _Wholesale(other, probe)
        : _Wholesale(probe, other),
    overrides: <Override>[capabilitiesAre(Capabilities.all)],
    reducedMotion: true,
  );
  await tester.pumpAndSettle();
  if (samples) {
    await tester.tap(find.text('Samples'));
    await tester.pumpAndSettle();
  }
  return probe;
}

void main() {
  pagedListTests(
    'Inquiries',
    open: (tester) => _open(tester, const InquiriesScreen()),
    row: (i) => 'Inquiry $i',
  );

  pagedListTests(
    'Wholesale orders',
    open: (tester) => _open(tester, const WholesaleOrdersScreen()),
    row: (i) => 'Order $i',
  );

  pagedListTests(
    'Sample requests',
    open: (tester) =>
        _open(tester, const WholesaleOrdersScreen(), samples: true),
    row: (i) => 'Sample $i',
  );
}
