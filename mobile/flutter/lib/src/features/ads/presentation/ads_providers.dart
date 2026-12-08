import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The signed-in account as ads see it (its own username, designer or not).
final FutureProvider<AdViewer> adsViewerProvider =
    FutureProvider.autoDispose<AdViewer>(
      (ref) => ref.watch(adsRepositoryProvider).viewer(),
    );

/// The viewer's campaigns, newest first. A store build that may not sell
/// promotion leaves drafts out: one cannot be sent from it, and a draft is
/// not a campaign the designer has (Settings lists Ads only for those).
final FutureProvider<List<Campaign>> adsCampaignsProvider =
    FutureProvider.autoDispose<List<Campaign>>((ref) async {
      // Unknown (loading, unreachable) reads as no buying, as everywhere.
      final buy = ref.watch(capabilitiesProvider).value?.buyPromotion ?? false;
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

/// The line under an advertiser's name on Ad Why ("Lagos · 12.4k
/// followers"): the city and the follower count of the advertiser's profile;
/// null when the profile has neither.
final FutureProviderFamily<String?, String> adAdvertiserLineProvider =
    FutureProvider.autoDispose.family<String?, String>((ref, username) async {
      final profile = await ref
          .watch(postRepositoryProvider)
          .publicProfile(username);
      return <String>[
        if ((profile.locality ?? '').isNotEmpty) profile.locality!,
        if (profile.followersCount > 0)
          '${formatCount(profile.followersCount)} followers',
      ].join(' · ');
    });
