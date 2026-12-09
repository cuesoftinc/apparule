import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';

/// The words the ads screens use, in one place.
abstract final class AdsText {
  static const String managerTitle = 'Your Campaigns';
  static const String receipts = 'Receipts';
  static const String newCampaign = 'New Campaign';
  static const String campaignDetail = 'Campaign Detail';
  static const String campaignReview = 'Campaign Review';
  static const String campaignPayment = 'Campaign Payment';
  static const String endCampaign = 'End Campaign';
  static const String addBudget = 'Add Budget';
  static const String pauseCampaign = 'Pause Campaign';
  static const String resumeCampaign = 'Resume Campaign';
  static const String loadFailed = 'Could not load your campaigns';
  static const String countriesFailed = 'Could not load countries. Try again.';
  static const String retry = 'Retry';
  static const String chooseCurrency = 'Choose the currency to pay in';
  static const String back = 'Back';
  static const String last30Days = 'Last 30 Days';
  static const String filterAll = 'All';
  static const String filterActive = 'Active';
  static const String filterScheduled = 'Scheduled';
  static const String filterEnded = 'Ended';
  static const String noCampaigns = 'No campaigns yet';
  static const String noCampaignsBody =
      'Boost a look to put it in front of more people.';
  static const String boostALook = 'Boost a Look';
  static const String noAccess = 'Ads are for designer accounts';
  static const String noAccessBody =
      'Become a designer to promote your looks to more people.';
  static const String becomeDesigner = 'Become a Designer';
  static const String minorNoAccess = 'Ads aren’t available for your account';
  static const String minorNoAccessBody =
      'Ads are for accounts aged 18 and over.';
  static const String sponsored = 'Sponsored';
}

String campaignStatusLabel(Campaign c) => switch (c.status) {
  CampaignStatus.draft => 'Draft',
  CampaignStatus.inReview => 'In Review',
  CampaignStatus.rejected => 'Rejected',
  CampaignStatus.approved => 'Approved',
  CampaignStatus.scheduled => 'Scheduled',
  CampaignStatus.active => 'Active',
  CampaignStatus.paused => 'Paused',
  CampaignStatus.budgetUsed => 'Budget Used',
  CampaignStatus.ended => 'Ended',
  CampaignStatus.cancelled => 'Cancelled',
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
String? campaignSpendLine(Campaign c, {bool buy = true}) {
  if (!buy) return _storeLine(c);
  if (c.status == CampaignStatus.scheduled ||
      c.status == CampaignStatus.approved) {
    final start = c.startsAt;
    return start == null ? null : 'Starts ${formatDayMonth(start.toLocal())}';
  }
  if (c.status == CampaignStatus.draft ||
      c.status == CampaignStatus.inReview ||
      c.status == CampaignStatus.rejected) {
    return formatMoney(c.budgetMinor, currency: c.currency);
  }
  return '${formatMoney(c.spentMinor, currency: c.currency)} of '
      '${formatMoney(c.budgetMinor, currency: c.currency)}';
}

String? _storeLine(Campaign c) {
  if (!c.paid) return null;
  if (c.status == CampaignStatus.scheduled ||
      c.status == CampaignStatus.approved) {
    final start = c.startsAt;
    return start == null ? null : 'Starts ${formatDayMonth(start.toLocal())}';
  }
  final dates = campaignDates(c);
  return dates.isEmpty ? null : dates;
}

/// "10 to 17 Dec 2026, 09:00" for a campaign's dates.
String campaignDates(Campaign c) {
  final start = c.startsAt?.toLocal();
  final end = c.endsAt?.toLocal();
  if (start == null || end == null) return '';
  final sameMonth = start.month == end.month && start.year == end.year;
  final startText = sameMonth ? '${start.day}' : formatDayMonth(start);
  return '$startText to ${formatDayMonth(end)} ${end.year}';
}

String placementsText(List<AdPlacement> placements) {
  final feed = placements.contains(AdPlacement.feed);
  final story = placements.contains(AdPlacement.story);
  if (feed && story) return 'Feed and Stories';
  return story ? 'Stories' : 'Feed';
}

String paymentErrorText(Object error) =>
    'Payment did not go through. Try again.';
