import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The viewer's campaigns, newest first, in pages. A store build that may not
/// sell promotion leaves drafts out: one cannot be sent from it, and a draft
/// is not a campaign the designer has (Settings lists Ads only for those).
class AdsCampaignsNotifier extends PagedNotifier<Campaign> {
  @override
  Future<PagedState<Campaign>> build() {
    // Unknown (loading, unreachable, cached) reads as no buying.
    ref.watch(capabilityAllowedProvider(Capability.buyPromotion));
    return super.build();
  }

  @override
  Future<PagedPage<Campaign>> fetchPage(String? cursor) async {
    final buy = ref.read(capabilityAllowedProvider(Capability.buyPromotion));
    final page = await ref
        .read(adsRepositoryProvider)
        .campaignsPage(cursor: cursor);
    return PagedPage<Campaign>(
      buy
          ? page.items
          : <Campaign>[
              for (final c in page.items)
                if (c.status != CampaignStatus.draft) c,
            ],
      page.nextCursor,
    );
  }

  @override
  Object keyOf(Campaign item) => item.id;
}

final AsyncNotifierProvider<AdsCampaignsNotifier, PagedState<Campaign>>
adsCampaignsProvider =
    AsyncNotifierProvider.autoDispose<
      AdsCampaignsNotifier,
      PagedState<Campaign>
    >(
      AdsCampaignsNotifier.new,
    );

/// One campaign.
final FutureProviderFamily<Campaign, String> adsCampaignProvider =
    FutureProvider.autoDispose.family<Campaign, String>(
      (ref, id) => ref.watch(adsRepositoryProvider).campaign(id),
    );

/// One campaign's report totals and days.
final FutureProviderFamily<CampaignReport, String> adsReportProvider =
    FutureProvider.autoDispose.family<CampaignReport, String>(
      (ref, id) => ref.watch(adsRepositoryProvider).report(id),
    );

/// The viewer's receipts, newest first, in pages.
class AdsReceiptsNotifier extends PagedNotifier<Receipt> {
  @override
  Future<PagedPage<Receipt>> fetchPage(String? cursor) =>
      ref.read(adsRepositoryProvider).receiptsPage(cursor: cursor);

  @override
  Object keyOf(Receipt item) =>
      item.id ?? '${item.campaignId}:${item.paidAt.toIso8601String()}';
}

final AsyncNotifierProvider<AdsReceiptsNotifier, PagedState<Receipt>>
adsReceiptsProvider =
    AsyncNotifierProvider.autoDispose<AdsReceiptsNotifier, PagedState<Receipt>>(
      AdsReceiptsNotifier.new,
    );

/// The promotion credit the viewer can spend (R112). A failed read is no
/// credit: paying works without it.
final FutureProvider<AdCredit> adsCreditProvider =
    FutureProvider.autoDispose<AdCredit>((ref) async {
      try {
        return await ref.watch(adsRepositoryProvider).credit();
      } on Object {
        return AdCredit.none;
      }
    });

/// How the credit shares a payment of [budgetMinor] in [currency] at VAT
/// [vatRateBps], for the iOS or the other build.
CreditSplit creditSplitFor(
  WidgetRef ref, {
  required String currency,
  required int budgetMinor,
  required int vatRateBps,
  required bool apple,
}) => splitCredit(
  availableMinor: ref.watch(adsCreditProvider).value?.of(currency) ?? 0,
  budgetMinor: budgetMinor,
  vatRateBps: vatRateBps,
  apple: apple,
);

/// The rate card in one currency (null asks for the viewer's default).
final FutureProviderFamily<RateCard, String?> adsRateCardProvider =
    FutureProvider.autoDispose.family<RateCard, String?>(
      (ref, currency) =>
          ref.watch(adsRepositoryProvider).rateCard(currency: currency),
    );

/// What the line under an advertiser's name on Ad Why is made of: the city
/// and the follower count of the advertiser's profile.
typedef AdAdvertiserLine = ({String locality, int followers});

/// The advertiser's profile facts for the line under their name on Ad Why
/// ("Lagos · 12.4k followers").
final FutureProviderFamily<AdAdvertiserLine, String> adAdvertiserLineProvider =
    FutureProvider.autoDispose.family<AdAdvertiserLine, String>((
      ref,
      username,
    ) async {
      final profile = await ref
          .watch(postRepositoryProvider)
          .publicProfile(username);
      return (
        locality: profile.locality ?? '',
        followers: profile.followersCount,
      );
    });

/// The Ad Why line: the city and the follower count; empty when the profile
/// has neither.
String adAdvertiserLineText(AppLocalizations l10n, AdAdvertiserLine line) =>
    <String>[
      if (line.locality.isNotEmpty) line.locality,
      if (line.followers > 0)
        l10n.adsFollowersCount(formatCount(line.followers)),
    ].join(' · ');
