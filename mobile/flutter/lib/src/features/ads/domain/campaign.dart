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
  ended;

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

  double get spendFraction => budgetMinor == 0 ? 0 : spentMinor / budgetMinor;

  Campaign copyWith({
    CampaignStatus? status,
    int? budgetMinor,
    int? spentMinor,
  }) => Campaign(
    id: id,
    owner: owner,
    name: name,
    status: status ?? this.status,
    creative: creative,
    budgetMinor: budgetMinor ?? this.budgetMinor,
    spentMinor: spentMinor ?? this.spentMinor,
    currency: currency,
    reached: reached,
    clicks: clicks,
    saves: saves,
    dailyReach: dailyReach,
    paidAt: paidAt,
    rejectionReasons: rejectionReasons,
    placements: placements,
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
  });

  final String campaignId;
  final String title;
  final int amountMinor;
  final String currency;
  final DateTime paidAt;
}

/// The audience estimate for a budget.
@immutable
class Estimate {
  const Estimate({
    required this.reachLow,
    required this.reachHigh,
    required this.belowMinimum,
    required this.minimumMinor,
  });

  final int reachLow;
  final int reachHigh;
  final bool belowMinimum;
  final int minimumMinor;
}
