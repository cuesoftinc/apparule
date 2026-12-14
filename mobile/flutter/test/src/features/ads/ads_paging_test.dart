import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/ad_receipts_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/paged_list_checks.dart';
import '../../../helpers/pump_app.dart';

/// 45 campaigns and 45 receipts in pages of 20, every page read recorded.
class _Ads extends AdsRepositoryFake {
  _Ads(this.probe);

  final PageProbe probe;

  @override
  Future<PagedPage<Campaign>> campaignsPage({
    CampaignStatus? status,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<Campaign>[
      for (var i = 0; i < 45; i++)
        Campaign(
          id: 'c$i',
          owner: 'maisonadaora',
          name: 'Campaign $i',
          status: CampaignStatus.active,
          creative: const Creative(mediaAsset: '', cta: 'Shop'),
          budgetMinor: 500000,
          spentMinor: 1000,
          currency: 'GBP',
          reached: 10,
          clicks: 1,
          saves: 0,
          dailyReach: const <int>[],
          paidAt: DateTime(2026, 12),
        ),
    ], cursor);
  }

  @override
  Future<PagedPage<Receipt>> receiptsPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(<Receipt>[
      for (var i = 0; i < 45; i++)
        Receipt(
          campaignId: 'c$i',
          title: 'Receipt $i',
          amountMinor: 500000,
          currency: 'GBP',
          paidAt: DateTime(2026, 12),
          id: 'r$i',
        ),
    ], cursor);
  }
}

Future<PageProbe> _open(WidgetTester tester, Widget screen) async {
  final probe = PageProbe();
  tester.view
    ..physicalSize = const Size(393, 700)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    adsRepository: _Ads(probe),
    overrides: <Override>[capabilitiesAre(Capabilities.all)],
    reducedMotion: true,
  );
  await tester.pumpAndSettle();
  return probe;
}

void main() {
  pagedListTests(
    'Ads campaigns',
    open: (tester) => _open(tester, const AdsManagerScreen()),
    row: (i) => 'Campaign $i',
  );

  pagedListTests(
    'Ad receipts',
    open: (tester) => _open(tester, const AdReceiptsScreen()),
    row: (i) => 'Receipt $i',
  );
}
