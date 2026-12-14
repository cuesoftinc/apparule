import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/core/ui/audience_selector.dart' show AdAudience;
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:flutter/foundation.dart';

/// VAT on an ad budget (C67): added on top of the budget, with its reason.
@immutable
class AdVat {
  const AdVat({
    required this.rateBps,
    required this.amountMinor,
    required this.reason,
  });

  static const AdVat none = AdVat(rateBps: 0, amountMinor: 0, reason: '');

  final int rateBps;
  final int amountMinor;
  final String reason;

  bool get charged => amountMinor > 0;

  /// 7.5 for 750 basis points.
  String get percent {
    final whole = rateBps ~/ 100;
    final tenth = rateBps % 100;
    return tenth == 0 ? '$whole' : '$whole.${tenth ~/ 10}';
  }
}

/// One currency an ad can be paid in, and whether its provider is set up.
@immutable
class AdCurrency {
  const AdCurrency({
    required this.code,
    required this.provider,
    required this.available,
  });

  final String code;
  final String provider;
  final bool available;
}

/// The rate card for a currency: the price per 1,000 and the minimum budget.
@immutable
class RateCard {
  const RateCard({
    required this.currency,
    required this.currencies,
    required this.minimumMinor,
    required this.feedCpmMinor,
    required this.storyCpmMinor,
  });

  /// Empty when the advertiser has no currency ads are priced in: the card
  /// then carries no prices, only [currencies] to choose from.
  final String currency;
  final List<AdCurrency> currencies;
  final int minimumMinor;
  final int feedCpmMinor;
  final int storyCpmMinor;
}

@immutable
class AudienceDraft {
  const AudienceDraft({
    this.kind = AdAudience.everyone,
    this.styleTags = const <String>[],
    this.country,
  });

  final AdAudience kind;
  final List<String> styleTags;

  /// The one country (ISO 3166) the ad is shown in; null shows it everywhere.
  final String? country;

  AudienceDraft copyWith({
    AdAudience? kind,
    List<String>? styleTags,
    String? country,
  }) => AudienceDraft(
    kind: kind ?? this.kind,
    styleTags: styleTags ?? this.styleTags,
    country: country ?? this.country,
  );

  @override
  bool operator ==(Object other) =>
      other is AudienceDraft &&
      other.kind == kind &&
      other.country == country &&
      listEquals(other.styleTags, styleTags);

  @override
  int get hashCode => Object.hash(kind, country, Object.hashAll(styleTags));

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    if (kind == AdAudience.interests) 'style_tags': styleTags,
    'regions': <Map<String, String>>[
      if (country case final code?) <String, String>{'country': code},
    ],
  };
}

/// A campaign as the create steps build it.
@immutable
class AdDraft {
  const AdDraft({
    required this.name,
    required this.placements,
    required this.audience,
    required this.currency,
    required this.budgetMinor,
    required this.startsAt,
    required this.endsAt,
    this.postId,
    this.mediaId,
    this.headline,
    this.cta = 'view_look',
  });

  final String name;
  final List<AdPlacement> placements;
  final AudienceDraft audience;
  final String currency;
  final int budgetMinor;
  final DateTime startsAt;
  final DateTime endsAt;
  final String? postId;
  final String? mediaId;
  final String? headline;
  final String cta;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'creative': postId != null
        ? <String, Object?>{
            'kind': 'promoted_post',
            'post_id': postId,
            'cta': cta,
          }
        : <String, Object?>{
            'kind': 'story_ad',
            'media_id': mediaId,
            'headline': headline,
            'cta': cta,
          },
    'placements': <String>[for (final p in placements) p.name],
    'audience': audience.toJson(),
    'currency': currency,
    'budget_minor': budgetMinor,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt.toUtc().toIso8601String(),
  };
}

/// How many people an audience reaches (D78): a figure rounded to 100, or
/// "Under 1,000" and no number.
@immutable
class AudienceSize {
  const AudienceSize({this.about, this.under});

  final int? about;
  final int? under;

  bool get isUnder => about == null;
}

/// What a campaign costs: the budget, VAT on top and the total charged.
@immutable
class AdCost {
  const AdCost({
    required this.budgetMinor,
    required this.vat,
    required this.totalMinor,
    required this.currency,
    this.creditMinor = 0,
  });

  final int budgetMinor;
  final AdVat vat;

  /// What the provider takes: the budget less the credit, plus VAT.
  final int totalMinor;
  final String currency;

  /// The part of the budget promotion credit pays (all of it when the
  /// checkout's provider is [creditProvider]).
  final int creditMinor;
}

/// The hosted checkout an approved campaign is paid through.
@immutable
class AdCheckout {
  const AdCheckout({
    required this.campaign,
    required this.provider,
    required this.reference,
    required this.cost,
    this.url,
    this.productId,
    this.appAccountToken,
  });

  final Campaign campaign;
  final String provider;
  final String reference;
  final AdCost cost;

  /// The provider's hosted page; null when the provider needs no page.
  final String? url;

  /// The App Store product that pays it ([appleProvider] only).
  final String? productId;

  /// The account token the App Store purchase must carry, so Apple's signed
  /// transaction names this charge ([appleProvider] only).
  final String? appAccountToken;

  /// Paid with the App Store, not a hosted page.
  bool get paidWithApple => provider == appleProvider;

  /// Paid in full with promotion credit: nothing to buy and no page.
  bool get paidWithCredit => provider == creditProvider;
}

/// The provider of a campaign promotion credit pays in full.
const String creditProvider = 'promo_credit';

/// What the account holds in promotion credit, per currency (R112): unspent
/// budget of an App Store campaign, spent on the next campaign on any
/// platform.
@immutable
class AdCredit {
  const AdCredit(this.balances);

  static const AdCredit none = AdCredit(<String, int>{});

  /// Minor units by currency code.
  final Map<String, int> balances;

  int of(String currency) => balances[currency] ?? 0;
}

/// The least cash a payment that also uses credit leaves for the checkout.
const int creditMinCashMinor = 100;

/// How promotion credit shares a payment (the server decides, this mirrors it
/// to show the price before paying): [credit] of the budget, [cash] for the
/// provider and the [vatMinor] on that cash.
@immutable
class CreditSplit {
  const CreditSplit({
    required this.credit,
    required this.cash,
    required this.vatMinor,
  });

  final int credit;
  final int cash;
  final int vatMinor;

  bool get covers => cash == 0 && credit > 0;
  bool get used => credit > 0;
}

/// Credit pays all of a budget it covers; otherwise, off iOS, it pays what it
/// can and leaves at least [creditMinCashMinor]; a tier bought with the App
/// Store cannot be split, so on iOS credit pays a whole budget or none of it.
CreditSplit splitCredit({
  required int availableMinor,
  required int budgetMinor,
  required int vatRateBps,
  required bool apple,
}) {
  int vatOn(int cash) => (cash * vatRateBps + 5000) ~/ 10000;
  if (availableMinor <= 0 || budgetMinor <= 0) {
    return CreditSplit(
      credit: 0,
      cash: budgetMinor,
      vatMinor: vatOn(budgetMinor),
    );
  }
  if (availableMinor >= budgetMinor) {
    return CreditSplit(credit: budgetMinor, cash: 0, vatMinor: 0);
  }
  final credit = apple
      ? 0
      : availableMinor < budgetMinor - creditMinCashMinor
      ? availableMinor
      : budgetMinor - creditMinCashMinor;
  if (credit <= 0) {
    return CreditSplit(
      credit: 0,
      cash: budgetMinor,
      vatMinor: vatOn(budgetMinor),
    );
  }
  final cash = budgetMinor - credit;
  return CreditSplit(credit: credit, cash: cash, vatMinor: vatOn(cash));
}

/// The provider an iOS campaign is paid through (Apple In-App Purchase).
const String appleProvider = 'apple_iap';

/// One consumable promotion tier: the App Store product that buys
/// [budgetMinor] (USD cents) of budget.
@immutable
class IapTier {
  const IapTier({
    required this.tier,
    required this.productId,
    required this.budgetMinor,
  });

  final int tier;
  final String productId;
  final int budgetMinor;
}

/// The tiers an iOS build buys a budget with, and whether the server
/// accepts them now.
@immutable
class IapCatalog {
  const IapCatalog({
    required this.currency,
    required this.available,
    required this.tiers,
  });

  final String currency;
  final bool available;
  final List<IapTier> tiers;

  /// The tier that credits exactly [budgetMinor], if any.
  IapTier? tierFor(int budgetMinor) =>
      tiers.where((t) => t.budgetMinor == budgetMinor).firstOrNull;
}

/// Where a transaction sent to the server stands: [settled] once the budget
/// is credited, so the app may finish the purchase.
@immutable
class IapTransactionState {
  const IapTransactionState({
    required this.settled,
    required this.campaignId,
    required this.reference,
  });

  final bool settled;
  final String campaignId;
  final String reference;
}

/// What paying came to once the provider answered.
enum AdPaymentState { pending, settled }

/// One day of a campaign's report.
@immutable
class ReportDay {
  const ReportDay({
    required this.day,
    required this.impressions,
    required this.reach,
    required this.clicks,
  });

  final DateTime day;
  final int impressions;
  final int reach;
  final int clicks;
}

/// A campaign's report totals and its days.
@immutable
class CampaignReport {
  const CampaignReport({
    required this.reach,
    required this.impressions,
    required this.clicks,
    required this.days,
    this.saves = 0,
  });

  static const CampaignReport empty = CampaignReport(
    reach: 0,
    impressions: 0,
    clicks: 0,
    days: <ReportDay>[],
  );

  final int reach;
  final int impressions;
  final int clicks;
  final List<ReportDay> days;

  /// Saves of the promoted post while the campaign ran (0 for a story ad).
  final int saves;
}

/// The ad behind a sponsored card, a story ad group or a menu: what the
/// engine served with it (the serve id, the creative and the advertiser).
@immutable
class ServedAd {
  const ServedAd({
    required this.serveId,
    required this.advertiser,
    required this.advertiserUsername,
    required this.kind,
    this.advertiserAvatar,
    this.postId,
    this.mediaUrl,
    this.headline,
    this.cta,
  });

  final String serveId;
  final String advertiser;
  final String advertiserUsername;
  final String? advertiserAvatar;

  /// `promoted_post` or `story_ad`.
  final String kind;
  final String? postId;
  final String? mediaUrl;
  final String? headline;
  final String? cta;
}

/// The label the engine's call-to-action key reads as.
String adCtaLabel(String? cta, [AppLocalizations? l10n]) => switch (cta) {
  'request_look' => l10n?.adsCtaRequestLook ?? 'Request This Look',
  'view_profile' => l10n?.adsCtaViewProfile ?? 'View Profile',
  'shop_the_look' ||
  'view_look' ||
  null => l10n?.adsCtaShopLook ?? 'Shop the Look',
  final other => other,
};

/// The call-to-action keys the creative step offers.
const List<String> adCtaKeys = <String>[
  'view_look',
  'request_look',
  'view_profile',
];

/// What the viewer lets ads use to pick them (the Ad Why controls): who they
/// follow, and where they are.
@immutable
class AdControls {
  const AdControls({this.useFollows = true, this.useLocation = true});

  final bool useFollows;
  final bool useLocation;
}
