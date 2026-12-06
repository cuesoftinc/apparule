import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

/// The signed-in account as ads see it (its own username, designer or not).
final FutureProvider<AdViewer> adsViewerProvider =
    FutureProvider.autoDispose<AdViewer>(
      (ref) => ref.watch(adsRepositoryProvider).viewer(),
    );

/// The viewer's campaigns, newest first.
final FutureProvider<List<Campaign>> adsCampaignsProvider =
    FutureProvider.autoDispose<List<Campaign>>(
      (ref) => ref.watch(adsRepositoryProvider).campaigns(),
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
