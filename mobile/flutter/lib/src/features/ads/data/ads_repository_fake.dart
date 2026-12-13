import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/core/ui/audience_selector.dart' show AdAudience;
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';

/// The TEST_MODE ads fake over the sample world. The rate card minimum is
/// 2,000 minor units of 100 (₦2,000); the creative check rejects a headline
/// that is empty.
class AdsRepositoryFake implements AdsRepository {
  /// With [apple], the fake sells like the iOS build: USD only, paid with the
  /// App Store tiers (the Settings of an iOS dev run).
  ///
  /// [credit] is the promotion credit the account holds, by currency.
  AdsRepositoryFake({
    String viewer = 'maisonadaora',
    this.apple = false,
    Map<String, int> credit = const <String, int>{},
  }) : _viewerName = viewer,
       _credit = <String, int>{...credit} {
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

  final String _viewerName;
  final bool apple;

  /// The promotion credit by currency, and what each payment started counts on.
  final Map<String, int> _credit;
  final Map<String, int> _creditOn = <String, int>{};
  final List<Campaign> _all = <Campaign>[];

  static const int minimumMinor = 200000;

  /// The smallest USD budget the App Store sells ([appleTiers]).
  static const int appleMinimumMinor = 1200;

  /// The tiers of `api/common/internal/iap/tiers.json` (a test pins them).
  static const List<IapTier> appleTiers = <IapTier>[
    IapTier(
      tier: 1,
      productId: 'io.cuesoft.apparule.promo.tier1',
      budgetMinor: 1500,
    ),
    IapTier(
      tier: 2,
      productId: 'io.cuesoft.apparule.promo.tier2',
      budgetMinor: 2500,
    ),
    IapTier(
      tier: 3,
      productId: 'io.cuesoft.apparule.promo.tier3',
      budgetMinor: 5000,
    ),
    IapTier(
      tier: 4,
      productId: 'io.cuesoft.apparule.promo.tier4',
      budgetMinor: 10000,
    ),
    IapTier(
      tier: 5,
      productId: 'io.cuesoft.apparule.promo.tier5',
      budgetMinor: 25000,
    ),
    IapTier(
      tier: 6,
      productId: 'io.cuesoft.apparule.promo.tier6',
      budgetMinor: 50000,
    ),
  ];

  int get _minimum => apple ? appleMinimumMinor : minimumMinor;

  Iterable<Campaign> get _mine => _all.where((c) => c.owner == _viewerName);

  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) async =>
      <Campaign>[
        for (final c in _mine)
          if (status == null || c.status == status) c,
      ]..sort((a, b) => b.paidAt.compareTo(a.paidAt));

  @override
  Future<PagedPage<Campaign>> campaignsPage({
    CampaignStatus? status,
    String? cursor,
  }) async => pageOfList(await campaigns(status: status), cursor);

  @override
  Future<Campaign> campaign(String id) async =>
      _all.firstWhere((c) => c.id == id);

  @override
  Future<AudienceSize> audienceSize(AudienceDraft audience) async =>
      switch (audience.kind) {
        AdAudience.followers => const AudienceSize(under: 1000),
        AdAudience.interests => AudienceSize(
          about: 4200 * audience.styleTags.length.clamp(1, 5),
        ),
        AdAudience.everyone => const AudienceSize(about: 18400),
      };

  @override
  Future<Estimate> estimate({
    required int budgetMinor,
    required String currency,
    required int days,
    List<AdPlacement> placements = const <AdPlacement>[
      AdPlacement.feed,
      AdPlacement.story,
    ],
    AudienceDraft audience = const AudienceDraft(),
    DateTime? startsAt,
  }) async {
    final below = budgetMinor < _minimum;
    final reach = (budgetMinor / 100 * 0.16 * (days / 7)).round();
    final impressions = (budgetMinor * 1000 / _cpmMinor).round();
    return Estimate(
      reachLow: below ? 0 : (reach * 0.6).round(),
      reachHigh: below ? 0 : reach,
      belowMinimum: below,
      minimumMinor: _minimum,
      impressionsLow: below ? 0 : (impressions * 0.75).round(),
      impressionsHigh: below ? 0 : (impressions * 1.25).round(),
      cpmMinor: _cpmMinor,
      vat: apple ? AdVat.none : _vatOf(budgetMinor),
    );
  }

  static const int _cpmMinor = 250000;

  AdVat _vatOf(int budgetMinor) => AdVat(
    rateBps: 750,
    amountMinor: (budgetMinor * 750 / 10000).round(),
    reason: 'VAT at 7.5% for advertisers in Nigeria',
  );

  static const List<AdCurrency> _currencies = <AdCurrency>[
    AdCurrency(code: 'NGN', provider: 'paystack', available: true),
    AdCurrency(code: 'USD', provider: 'stripe', available: true),
    AdCurrency(code: 'GBP', provider: 'stripe', available: true),
    AdCurrency(code: 'EUR', provider: 'stripe', available: true),
  ];

  /// Like `GET /ads/rate-card`: the card in the currency asked for, a
  /// `currency_unsupported` refusal for one ads are not sold in.
  @override
  Future<RateCard> rateCard({String? currency, String? region}) async {
    if (apple) {
      return const RateCard(
        currency: 'USD',
        currencies: <AdCurrency>[
          AdCurrency(code: 'USD', provider: appleProvider, available: true),
        ],
        minimumMinor: appleMinimumMinor,
        feedCpmMinor: _cpmMinor,
        storyCpmMinor: 300000,
      );
    }
    final code = currency?.trim().toUpperCase() ?? '';
    if (code.isNotEmpty && !_currencies.any((c) => c.code == code)) {
      throw ApiFailure(
        'That currency isn’t available for ads',
        status: 422,
        code: 'currency_unsupported',
      );
    }
    // With no currency named, the sample advertiser's own (the first listed).
    return RateCard(
      currency: code.isEmpty ? _currencies.first.code : code,
      currencies: _currencies,
      minimumMinor: minimumMinor,
      feedCpmMinor: _cpmMinor,
      storyCpmMinor: 300000,
    );
  }

  Campaign _swap(String id, Campaign Function(Campaign c) change) {
    final i = _all.indexWhere((c) => c.id == id);
    return _all[i] = change(_all[i]);
  }

  @override
  Future<String> uploadCreative(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) async => source;

  @override
  Future<Campaign> create(AdDraft draft) async {
    final creative = Creative(
      mediaAsset: draft.mediaId ?? sampleLookAsset('adaora-ivory-mermaid'),
      cta: adCtaLabel(draft.cta),
      headline: draft.headline,
    );
    final rejected =
        draft.postId == null && (creative.headline ?? '').trim().isEmpty;
    final campaign = Campaign(
      id: 'cmp-own-${_all.length + 1}',
      owner: _viewerName,
      name: draft.name,
      status: rejected ? CampaignStatus.rejected : CampaignStatus.approved,
      creative: creative,
      budgetMinor: draft.budgetMinor,
      spentMinor: 0,
      currency: draft.currency,
      paid: false,
      vat: _vatOf(draft.budgetMinor),
      startsAt: draft.startsAt,
      endsAt: draft.endsAt,
      reached: 0,
      clicks: 0,
      saves: 0,
      dailyReach: const <int>[0, 0, 0, 0, 0, 0, 0],
      paidAt: sampleNow,
      rejectionReasons: rejected
          ? const <String>['The ad needs a headline']
          : const <String>[],
      postId: draft.postId,
      placements: draft.placements,
      audience: draft.audience,
      ctaKey: draft.cta,
      mediaId: draft.mediaId,
    );
    _all.add(campaign);
    return campaign;
  }

  @override
  Future<Campaign> update(String id, AdDraft draft) async => _swap(
    id,
    (c) => Campaign(
      id: c.id,
      owner: c.owner,
      name: draft.name,
      status: CampaignStatus.draft,
      creative: Creative(
        mediaAsset: draft.mediaId ?? c.creative.mediaAsset,
        cta: adCtaLabel(draft.cta),
        headline: draft.headline,
      ),
      budgetMinor: draft.budgetMinor,
      spentMinor: 0,
      currency: c.currency,
      paid: false,
      vat: _vatOf(draft.budgetMinor),
      startsAt: draft.startsAt,
      endsAt: draft.endsAt,
      reached: 0,
      clicks: 0,
      saves: 0,
      dailyReach: c.dailyReach,
      paidAt: c.paidAt,
      postId: draft.postId,
      placements: draft.placements,
      audience: draft.audience,
      ctaKey: draft.cta,
      mediaId: draft.mediaId,
    ),
  );

  @override
  Future<Campaign> appeal(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.inReview));

  @override
  Future<Campaign> submit(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.inReview));

  @override
  Future<AdCheckout> pay(String id) async {
    final c = await campaign(id);
    final vatRate = _vatOf(c.budgetMinor).rateBps;
    final split = splitCredit(
      availableMinor: _credit[c.currency] ?? 0,
      budgetMinor: c.budgetMinor,
      vatRateBps: vatRate,
      apple: apple,
    );
    _creditOn[id] = split.credit;
    if (split.covers) {
      return AdCheckout(
        campaign: c,
        provider: creditProvider,
        reference: 'adc_fake_$id',
        cost: AdCost(
          budgetMinor: c.budgetMinor,
          vat: AdVat.none,
          totalMinor: 0,
          currency: c.currency,
          creditMinor: c.budgetMinor,
        ),
      );
    }
    if (apple) {
      final tier = appleTiers.where((t) => t.budgetMinor == c.budgetMinor);
      if (tier.isEmpty) {
        throw ApiFailure(
          'This campaign can’t be bought with the App Store',
          status: 409,
          code: 'iap_budget_not_a_tier',
        );
      }
      final token = '00000000-0000-4000-8000-${id.padLeft(12, '0')}';
      _appleTokens[token] = id;
      return AdCheckout(
        campaign: c,
        provider: appleProvider,
        reference: 'adc_fake_$id',
        productId: tier.first.productId,
        appAccountToken: token,
        cost: AdCost(
          budgetMinor: c.budgetMinor,
          vat: AdVat.none,
          totalMinor: c.budgetMinor,
          currency: 'USD',
        ),
      );
    }
    final vat = _vatOf(split.cash);
    return AdCheckout(
      campaign: c,
      provider: 'paystack',
      reference: 'adc_fake_$id',
      cost: AdCost(
        budgetMinor: c.budgetMinor,
        vat: vat,
        totalMinor: split.cash + vat.amountMinor,
        currency: c.currency,
        creditMinor: split.credit,
      ),
    );
  }

  @override
  Future<AdCredit> credit() async => AdCredit(<String, int>{
    for (final e in _credit.entries)
      if (e.value > 0) e.key: e.value,
  });

  @override
  Future<IapCatalog> iapProducts() async =>
      IapCatalog(currency: 'USD', available: apple, tiers: appleTiers);

  /// The account token each App Store checkout handed out, by campaign.
  final Map<String, String> _appleTokens = <String, String>{};

  /// Transactions the fake has credited, so a replay credits nothing twice.
  final Set<String> _appleCredited = <String>{};

  @override
  Future<IapTransactionState> verifyAppleTransaction(
    String signedTransaction,
  ) async {
    // The fake store signs `signed.<product>.<token>.<n>`.
    final parts = signedTransaction.split('.');
    final id = parts.length >= 4 ? _appleTokens[parts[parts.length - 2]] : null;
    if (id == null) {
      throw ApiFailure(
        'That purchase does not match a charge',
        status: 409,
        code: 'iap_unknown_charge',
      );
    }
    if (_appleCredited.add(signedTransaction)) {
      _swap(id, (c) => c.copyWith(status: CampaignStatus.active));
    }
    return IapTransactionState(
      settled: true,
      campaignId: id,
      reference: 'adc_fake_$id',
    );
  }

  @override
  Future<AdPaymentState> verifyPayment(String id, String reference) async {
    final used = _creditOn.remove(id) ?? 0;
    if (used > 0) {
      final cur = (await campaign(id)).currency;
      _credit[cur] = (_credit[cur] ?? 0) - used;
    }
    _swap(
      id,
      (c) => c.copyWith(
        status: (c.startsAt ?? sampleNow).isAfter(sampleNow)
            ? CampaignStatus.scheduled
            : CampaignStatus.active,
      ),
    );
    return AdPaymentState.settled;
  }

  @override
  Future<Campaign> cancel(String id) async =>
      _swap(id, (c) => c.copyWith(status: CampaignStatus.cancelled));

  @override
  Future<CampaignReport> report(String id) async {
    final c = await campaign(id);
    return CampaignReport(
      reach: c.reached,
      impressions: c.reached * 2,
      clicks: c.clicks,
      saves: c.saves,
      days: <ReportDay>[
        for (var i = 0; i < c.dailyReach.length; i++)
          ReportDay(
            day: sampleNow.subtract(Duration(days: c.dailyReach.length - i)),
            impressions: c.dailyReach[i] * 2,
            reach: c.dailyReach[i],
            clicks: 0,
          ),
      ],
    );
  }

  @override
  Future<Receipt> receipt(String id) async =>
      _receipts().firstWhere((r) => r.campaignId == id || r.id == id);

  @override
  Future<List<String>> why(String serveId) async => const <String>[
    'You follow designers who make Ankara and Aso Oke',
    'You are in Lagos, where this designer ships',
  ];

  @override
  Future<void> hide(String serveId, {String? reason}) async {}

  @override
  Future<void> reportAd(String serveId, {required String reason}) async {}

  AdControls _controls = const AdControls();

  @override
  Future<AdControls> controls() async => _controls;

  @override
  Future<AdControls> setControls({bool? useFollows, bool? useLocation}) async =>
      _controls = AdControls(
        useFollows: useFollows ?? _controls.useFollows,
        useLocation: useLocation ?? _controls.useLocation,
      );

  @override
  Future<void> event(String serveId, {required bool click}) async {}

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
  Future<AdCheckout> addBudget(String id, int extraMinor) async {
    final c = _swap(
      id,
      (c) => c.copyWith(
        budgetMinor: c.budgetMinor + extraMinor,
        status: c.status == CampaignStatus.budgetUsed
            ? CampaignStatus.active
            : c.status,
      ),
    );
    final vat = _vatOf(extraMinor);
    return AdCheckout(
      campaign: c,
      provider: 'paystack',
      reference: 'adc_fake_${id}_top',
      cost: AdCost(
        budgetMinor: extraMinor,
        vat: vat,
        totalMinor: extraMinor + vat.amountMinor,
        currency: c.currency,
      ),
    );
  }

  @override
  Future<PagedPage<Receipt>> receiptsPage({String? cursor}) async =>
      pageOfList(_receipts(), cursor);

  List<Receipt> _receipts() => <Receipt>[
    for (final c in _mine)
      if (c.status != CampaignStatus.draft &&
          c.status != CampaignStatus.rejected)
        Receipt(
          campaignId: c.id,
          title: c.name,
          amountMinor: c.budgetMinor,
          currency: c.currency,
          paidAt: c.paidAt,
          id: 'rcp-${c.id}',
          number: 'APR-AD-202612-${c.id.hashCode.abs() % 99999}',
          vat: _vatOf(c.budgetMinor),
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
