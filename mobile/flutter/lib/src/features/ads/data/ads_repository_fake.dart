import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';

/// The TEST_MODE ads fake over the sample world. The rate card minimum is
/// 2,000 minor units of 100 (₦2,000); the creative check rejects a headline
/// that is empty.
class AdsRepositoryFake implements AdsRepository {
  AdsRepositoryFake({this.viewer = 'amara.designs'}) {
    for (final c in sampleCampaigns) {
      _all.add(
        Campaign(
          id: c.id,
          owner: c.owner,
          name: c.name,
          status: CampaignStatus.fromWireName(c.status),
          creative: Creative(
            mediaAsset: sampleLookAsset(c.still),
            cta: c.cta,
            headline: c.name,
          ),
          budgetMinor: c.budget.minor,
          spentMinor: c.spent.minor,
          currency: c.budget.currency,
          reached: c.reached,
          clicks: c.clicks,
          saves: c.saves,
          dailyReach: c.dailyReach,
          paidAt: c.paidAt,
          rejectionReasons: c.rejectionReasons,
        ),
      );
    }
  }

  final String viewer;
  final List<Campaign> _all = <Campaign>[];

  static const int minimumMinor = 200000;

  Iterable<Campaign> get _mine => _all.where((c) => c.owner == viewer);

  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) async =>
      <Campaign>[
        for (final c in _mine)
          if (status == null || c.status == status) c,
      ]..sort((a, b) => b.paidAt.compareTo(a.paidAt));

  @override
  Future<Campaign> campaign(String id) async =>
      _all.firstWhere((c) => c.id == id);

  @override
  Future<Estimate> estimate({
    required int budgetMinor,
    required String currency,
    required int days,
  }) async {
    final below = budgetMinor < minimumMinor;
    final reach = (budgetMinor / 100 * 0.16 * (days / 7)).round();
    return Estimate(
      reachLow: below ? 0 : (reach * 0.6).round(),
      reachHigh: below ? 0 : reach,
      belowMinimum: below,
      minimumMinor: minimumMinor,
    );
  }

  Campaign _swap(String id, Campaign Function(Campaign c) change) {
    final i = _all.indexWhere((c) => c.id == id);
    return _all[i] = change(_all[i]);
  }

  @override
  Future<Campaign> submit({
    required Creative creative,
    required String name,
    required int budgetMinor,
    required String currency,
  }) async {
    final rejected = (creative.headline ?? '').trim().isEmpty;
    final campaign = Campaign(
      id: 'cmp-own-${_all.length + 1}',
      owner: viewer,
      name: name,
      status: rejected ? CampaignStatus.rejected : CampaignStatus.inReview,
      creative: creative,
      budgetMinor: budgetMinor,
      spentMinor: 0,
      currency: currency,
      reached: 0,
      clicks: 0,
      saves: 0,
      dailyReach: const <int>[0, 0, 0, 0, 0, 0, 0],
      paidAt: sampleNow,
      rejectionReasons: rejected
          ? const <String>['The ad needs a headline']
          : const <String>[],
    );
    _all.add(campaign);
    return campaign;
  }

  @override
  Future<Receipt> pay(String id) async {
    final c = await campaign(id);
    return Receipt(
      campaignId: id,
      title: c.name,
      amountMinor: c.budgetMinor,
      currency: c.currency,
      paidAt: c.paidAt,
    );
  }

  @override
  Future<Campaign> pause(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.paused));

  @override
  Future<Campaign> resume(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.active));

  @override
  Future<Campaign> end(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.ended));

  @override
  Future<Campaign> addBudget(String id, int extraMinor) async => _swap(
    id,
    (c) => c.copyWith(
      budgetMinor: c.budgetMinor + extraMinor,
      status: c.status == CampaignStatus.budgetUsed
          ? CampaignStatus.active
          : c.status,
    ),
  );

  @override
  Future<List<Receipt>> receipts() async => <Receipt>[
    for (final c in _mine)
      if (c.status != CampaignStatus.draft &&
          c.status != CampaignStatus.rejected)
        Receipt(
          campaignId: c.id,
          title: c.name,
          amountMinor: c.budgetMinor,
          currency: c.currency,
          paidAt: c.paidAt,
        ),
  ];

  @override
  Future<Campaign?> servedFor(AdPlacement placement) async {
    final live = _all.where(
      (c) =>
          c.status == CampaignStatus.active && c.placements.contains(placement),
    );
    return live.isEmpty ? null : live.last;
  }
}
