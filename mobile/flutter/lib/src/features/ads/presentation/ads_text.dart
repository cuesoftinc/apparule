import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:intl/intl.dart';

String campaignStatusLabel(AppLocalizations l10n, Campaign c) =>
    switch (c.status) {
      CampaignStatus.draft => l10n.adsStatusDraft,
      CampaignStatus.inReview => l10n.adsStatusInReview,
      CampaignStatus.rejected => l10n.adsStatusRejected,
      CampaignStatus.approved => l10n.adsStatusApproved,
      CampaignStatus.scheduled => l10n.adsStatusScheduled,
      CampaignStatus.active => l10n.adsStatusActive,
      CampaignStatus.paused => l10n.adsStatusPaused,
      CampaignStatus.budgetUsed => l10n.adsStatusBudgetUsed,
      CampaignStatus.ended => l10n.adsStatusEnded,
      CampaignStatus.cancelled => l10n.adsStatusCancelled,
    };

CampaignRowStatus campaignRowStatus(CampaignStatus s) => switch (s) {
  CampaignStatus.draft => CampaignRowStatus.draft,
  CampaignStatus.inReview => CampaignRowStatus.inReview,
  CampaignStatus.rejected => CampaignRowStatus.rejected,
  CampaignStatus.approved ||
  CampaignStatus.scheduled => CampaignRowStatus.scheduled,
  CampaignStatus.active => CampaignRowStatus.active,
  CampaignStatus.paused => CampaignRowStatus.paused,
  CampaignStatus.budgetUsed => CampaignRowStatus.budgetUsed,
  CampaignStatus.ended || CampaignStatus.cancelled => CampaignRowStatus.ended,
};

/// Whether [c] is still at review (a draft, in review, rejected, or approved
/// and not paid): its screen is Campaign Review wherever it is opened from,
/// since Campaign Detail's spend and reach describe an ad that runs.
bool campaignAtReview(Campaign c) => switch (c.status) {
  CampaignStatus.draft ||
  CampaignStatus.inReview ||
  CampaignStatus.rejected => true,
  CampaignStatus.approved => !c.paid,
  _ => false,
};

/// "₦8,400 of ₦12,500", or "Starts 10 Dec" before it runs. Where [buy] is
/// off (a store build) the line names no amount: an ad not paid for has none
/// (nothing in the app can pay for or start it), a paid one waiting to run
/// says when it starts, and one that runs or ran shows its dates.
String? campaignSpendLine(
  AppLocalizations l10n,
  Campaign c, {
  bool buy = true,
}) {
  if (!buy) return _storeLine(l10n, c);
  if (c.status == CampaignStatus.scheduled ||
      c.status == CampaignStatus.approved) {
    final start = c.startsAt;
    return start == null
        ? null
        : l10n.adsStartsOn(formatDayMonth(start.toLocal()));
  }
  if (c.status == CampaignStatus.draft ||
      c.status == CampaignStatus.inReview ||
      c.status == CampaignStatus.rejected) {
    return formatMoney(c.budgetMinor, currency: c.currency);
  }
  return l10n.adsSpentOf(
    formatMoney(c.spentMinor, currency: c.currency),
    formatMoney(c.budgetMinor, currency: c.currency),
  );
}

String? _storeLine(AppLocalizations l10n, Campaign c) {
  if (!c.paid) return null;
  if (c.status == CampaignStatus.scheduled ||
      c.status == CampaignStatus.approved) {
    final start = c.startsAt;
    return start == null
        ? null
        : l10n.adsStartsOn(formatDayMonth(start.toLocal()));
  }
  final dates = campaignDates(l10n, c);
  return dates.isEmpty ? null : dates;
}

/// "10 to 17 Dec 2026, 09:00" for a campaign's dates.
String campaignDates(AppLocalizations l10n, Campaign c) {
  final start = c.startsAt?.toLocal();
  final end = c.endsAt?.toLocal();
  if (start == null || end == null) return '';
  final sameMonth = start.month == end.month && start.year == end.year;
  final startText = sameMonth ? '${start.day}' : formatDayMonth(start);
  return l10n.adsDatesRange(startText, formatDayMonth(end), '${end.year}');
}

String placementsText(AppLocalizations l10n, List<AdPlacement> placements) {
  final feed = placements.contains(AdPlacement.feed);
  final story = placements.contains(AdPlacement.story);
  if (feed && story) return l10n.adsPlacementFeedAndStories;
  return story ? l10n.adsPlacementStories : l10n.adsPlacementFeed;
}

String paymentErrorText(AppLocalizations l10n, Object error) =>
    switch (apiErrorCode(error)) {
      'iap_budget_not_a_tier' ||
      'iap_currency_unsupported' => l10n.adsIapNotATier,
      _ => l10n.adsPaymentFailed,
    };

// dart format off
/// English short weekday and month names; intl has no English data to read
/// before the app loads it.
const List<String> _enWeekdays = <String>[
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun', // l10n-ok
];
const List<String> _enMonths = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', // l10n-ok
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec', // l10n-ok
];
// dart format on

/// [pattern] in the app's language through intl; English keeps its own
/// short names, and a language intl has no data for reads as English.
String _dated(
  AppLocalizations l10n,
  DateTime at,
  String pattern,
  String Function() english,
) {
  if (l10n.localeName == 'en') return english();
  try {
    return DateFormat(pattern, l10n.localeName).format(at.toLocal());
  } on Object {
    return english();
  }
}

/// `Mon`, the day's short weekday name.
String adsWeekdayShort(AppLocalizations l10n, DateTime d) =>
    _dated(l10n, d, 'E', () => _enWeekdays[d.weekday - 1]);

/// `M`, the day's one-letter weekday under a chart bar.
String adsWeekdayInitial(AppLocalizations l10n, DateTime d) => _dated(
  l10n,
  d,
  'EEEEE',
  () => _enWeekdays[d.weekday - 1].substring(0, 1),
);

/// `10 Dec 2026`.
String adsDayMonthYear(AppLocalizations l10n, DateTime d) => _dated(
  l10n,
  d,
  'd MMM y',
  () => '${d.day} ${_enMonths[d.month - 1]} ${d.year}',
);

/// The audience interest tag as the chip names it; a tag with no name reads
/// as itself.
String adsInterestLabel(AppLocalizations l10n, String tag) => switch (tag) {
  'Ankara' => l10n.adsInterestAnkara,
  'Aso Oke' => l10n.adsInterestAsoOke, // l10n-ok
  'Bridal' => l10n.adsInterestBridal,
  'Menswear' => l10n.adsInterestMenswear,
  'Lace' => l10n.adsInterestLace,
  'Streetwear' => l10n.adsInterestStreetwear,
  _ => tag,
};

/// The call-to-action key as the create form names it.
String adsCtaName(AppLocalizations l10n, String key) => switch (key) {
  'view_look' => l10n.adsCtaShopLook,
  'request_look' => l10n.adsCtaRequestLook,
  'view_profile' => l10n.adsCtaViewProfile,
  _ => key,
};

/// The sentence for a review rejection code from the engine; any other text
/// (a fake's own sentence) reads as it is.
String rejectionReasonText(AppLocalizations l10n, String code) =>
    switch (code) {
      'not_fashion' => l10n.adsRejectNotFashion,
      'unsafe' => l10n.adsRejectUnsafe,
      'misleading' => l10n.adsRejectMisleading,
      'prohibited_product' => l10n.adsRejectProhibitedProduct,
      'text_policy' => l10n.adsRejectTextPolicy,
      'low_quality' => l10n.adsRejectLowQuality,
      'review_failed' => l10n.adsRejectReviewFailed,
      _ => code,
    };
