import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The viewer's campaigns, newest first. A store build that may not sell
/// promotion leaves drafts out: one cannot be sent from it, and a draft is
/// not a campaign the designer has (Settings lists Ads only for those).
final FutureProvider<List<Campaign>> adsCampaignsProvider =
    FutureProvider.autoDispose<List<Campaign>>((ref) async {
      // Unknown (loading, unreachable, cached) reads as no buying.
      final buy = ref.watch(capabilityAllowedProvider(Capability.buyPromotion));
      final all = await ref.watch(adsRepositoryProvider).campaigns();
      return buy
          ? all
          : <Campaign>[
              for (final c in all)
                if (c.status != CampaignStatus.draft) c,
            ];
    });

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

/// The viewer's receipts, newest first.
final FutureProvider<List<Receipt>> adsReceiptsProvider =
    FutureProvider.autoDispose<List<Receipt>>(
      (ref) => ref.watch(adsRepositoryProvider).receipts(),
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
