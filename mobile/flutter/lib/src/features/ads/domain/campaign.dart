import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:flutter/foundation.dart';

/// The statuses of a campaign (Ads Manager).
enum CampaignStatus {
  draft,
  inReview,
  rejected,
  scheduled,
  active,
  paused,
  budgetUsed,
  ended,
  approved,
  cancelled;

  /// The wire name, `in_review`.
  String get wireName => switch (this) {
    CampaignStatus.inReview => 'in_review',
    CampaignStatus.budgetUsed => 'budget_used',
    _ => name,
  };

  static CampaignStatus fromWireName(String value) =>
      values.firstWhere((s) => s.wireName == value);
}

/// Where an ad is served.
enum AdPlacement { feed, story }

/// An ad creative: the media and its call to action.
@immutable
class Creative {
  const Creative({required this.mediaAsset, required this.cta, this.headline});

  final String mediaAsset;
  final String cta;
  final String? headline;
}

/// One campaign. Money is in minor units with an ISO currency; screens show
/// it through `formatMoney`.
@immutable
class Campaign {
  const Campaign({
    required this.id,
    required this.owner,
    required this.name,
    required this.status,
    required this.creative,
    required this.budgetMinor,
    required this.spentMinor,
    required this.currency,
    required this.reached,
    required this.clicks,
    required this.saves,
    required this.dailyReach,
    required this.paidAt,
    this.rejectionReasons = const <String>[],
    this.placements = const <AdPlacement>[AdPlacement.feed, AdPlacement.story],
    this.mediaUrl,
    this.postId,
    this.startsAt,
    this.endsAt,
    this.pausedReason,
    this.paid = true,
    this.vat = AdVat.none,
    this.paidVia,
    this.audience,
    this.ctaKey,
    this.mediaId,
  });

  final String id;
  final String owner;
  final String name;
  final CampaignStatus status;
  final Creative creative;
  final int budgetMinor;
  final int spentMinor;
  final String currency;
  final int reached;
  final int clicks;
  final int saves;
  final List<int> dailyReach;
  final DateTime paidAt;
  final List<String> rejectionReasons;
  final List<AdPlacement> placements;

  /// The served creative picture, when the engine gave one.
  final String? mediaUrl;

  /// The post a promoted-post campaign boosts.
  final String? postId;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? pausedReason;

  /// False until the budget is paid (draft, in review, approved).
  final bool paid;

  /// VAT on the budget (C67), zero until the engine computes it.
  final AdVat vat;

  /// How the budget was first paid (`paystack`, `stripe` or `apple_iap`).
  final String? paidVia;

  /// The audience rule, the button key and the story photo's media id: what
  /// Edit Ad puts back in the form. Null on the sample campaigns.
  final AudienceDraft? audience;
  final String? ctaKey;
  final String? mediaId;

  /// Paid with the App Store: Apple, not Apparule, returns what is unspent.
  bool get paidWithApple => paidVia == 'apple_iap';

  /// Paid with promotion credit alone.
  bool get paidWithCredit => paidVia == 'promo_credit';

  /// Its unspent budget comes back as promotion credit, never as money.
  bool get returnsAsCredit => paidWithApple || paidWithCredit;

  int get remainingMinor => budgetMinor - spentMinor;

  double get spendFraction => budgetMinor == 0 ? 0 : spentMinor / budgetMinor;

  Campaign copyWith({
    CampaignStatus? status,
    int? budgetMinor,
    int? spentMinor,
    int? reached,
    int? clicks,
    int? saves,
    List<int>? dailyReach,
  }) => Campaign(
    id: id,
    owner: owner,
    name: name,
    status: status ?? this.status,
    creative: creative,
    budgetMinor: budgetMinor ?? this.budgetMinor,
    spentMinor: spentMinor ?? this.spentMinor,
    currency: currency,
    reached: reached ?? this.reached,
    clicks: clicks ?? this.clicks,
    saves: saves ?? this.saves,
    dailyReach: dailyReach ?? this.dailyReach,
    paidAt: paidAt,
    rejectionReasons: rejectionReasons,
    placements: placements,
    mediaUrl: mediaUrl,
    postId: postId,
    startsAt: startsAt,
    endsAt: endsAt,
    pausedReason: pausedReason,
    paid: paid,
    vat: vat,
    paidVia: paidVia,
    audience: audience,
    ctaKey: ctaKey,
    mediaId: mediaId,
  );
}

/// A payment receipt; its amount and date equal the campaign's payment.
@immutable
class Receipt {
  const Receipt({
    required this.campaignId,
    required this.title,
    required this.amountMinor,
    required this.currency,
    required this.paidAt,
    this.id,
    this.number,
    this.vat = AdVat.none,
    this.provider,
    this.pdfUrl,
    this.creditMinor = 0,
  });

  final String campaignId;
  final String title;

  /// The budget bought, before VAT.
  final int amountMinor;
  final String currency;
  final DateTime paidAt;
  final String? id;
  final String? number;
  final AdVat vat;
  final String? provider;
  final String? pdfUrl;

  /// The part of the budget promotion credit paid (all of [amountMinor] when
  /// [paidWithCredit]).
  final int creditMinor;

  bool get paidWithCredit => provider == 'promo_credit';

  /// The whole budget the receipt bought: the cash part and the credit part.
  int get budgetMinor =>
      paidWithCredit ? amountMinor : amountMinor + creditMinor;

  /// What the advertiser paid in cash: the cash part and the VAT on top,
  /// nothing for a payment the credit made.
  int get totalMinor => paidWithCredit ? 0 : amountMinor + vat.amountMinor;
}

/// The audience estimate for a budget.
@immutable
class Estimate {
  const Estimate({
    required this.reachLow,
    required this.reachHigh,
    required this.belowMinimum,
    required this.minimumMinor,
    this.impressionsLow = 0,
    this.impressionsHigh = 0,
    this.audienceUnder,
    this.cpmMinor = 0,
    this.vat = AdVat.none,
  });

  final int reachLow;
  final int reachHigh;
  final bool belowMinimum;
  final int minimumMinor;
  final int impressionsLow;
  final int impressionsHigh;

  /// Set when the audience is too small to name (D78): "Under 1,000".
  final int? audienceUnder;
  final int cpmMinor;
  final AdVat vat;
}
