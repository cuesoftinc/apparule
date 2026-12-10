import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ads: campaigns, estimates, submitting and paying, pause and end,
/// receipts, and the ad served into a placement.
abstract class AdsRepository {
  /// The viewer's campaigns, newest first; [status] limits to one.
  Future<List<Campaign>> campaigns({CampaignStatus? status});

  /// One page of [campaigns].
  Future<PagedPage<Campaign>> campaignsPage({
    CampaignStatus? status,
    String? cursor,
  });

  Future<Campaign> campaign(String id);

  /// The prices, the minimum budget and the currencies the ads can be paid in.
  /// With no [currency] the card is in the account's own currency, else that
  /// of [region] (the viewer's own region); none is ever assumed.
  Future<RateCard> rateCard({String? currency, String? region});

  /// The reach for a budget over [days]; below the rate card minimum it
  /// says so. [startsAt] and [placements] refine what the engine prices.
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
  });

  /// How many people [audience] reaches: a figure, or "under 1,000".
  Future<AudienceSize> audienceSize(AudienceDraft audience);

  /// Uploads a story ad's photo (a device path or a bundled asset) through
  /// the gate and answers its media id.
  Future<String> uploadCreative(
    String source, {
    void Function(double fraction)? onProgress,

    /// The safety check is starting after a quiet spell; the photo goes again.
    void Function()? onSafetyCheckStarting,
  });

  /// Saves a draft and submits it for review; a deterministic check approves
  /// or rejects it.
  Future<Campaign> create(AdDraft draft);

  /// Saves an edit of a draft or rejected campaign (a rejected one becomes a
  /// draft again); [submit] sends it for review.
  Future<Campaign> update(String id, AdDraft draft);

  /// Ask for Another Look: a rejected ad goes to a person unchanged.
  Future<Campaign> appeal(String id);

  /// Submits a draft (or a rejected campaign after an edit) for review.
  Future<Campaign> submit(String id);

  /// Starts the hosted checkout of an approved campaign: the budget plus
  /// VAT (C67).
  Future<AdCheckout> pay(String id);

  /// The promotion credit the account can spend, per currency.
  Future<AdCredit> credit();

  /// The App Store consumables an iOS build buys a budget with.
  Future<IapCatalog> iapProducts();

  /// Sends a StoreKit 2 signed transaction ([signedTransaction], its JWS) to
  /// the server, which checks it against Apple and credits the budget; the
  /// same transaction sent again answers where it stands.
  Future<IapTransactionState> verifyAppleTransaction(String signedTransaction);

  /// Asks the engine whether the checkout [reference] was paid.
  Future<AdPaymentState> verifyPayment(String id, String reference);

  Future<Campaign> pause(String id);

  Future<Campaign> resume(String id);

  Future<Campaign> end(String id);

  /// Cancels an approved campaign that has not run.
  Future<Campaign> cancel(String id);

  /// Raises the budget by [extraMinor]; the engine answers with the top-up
  /// checkout.
  Future<AdCheckout> addBudget(String id, int extraMinor);

  Future<CampaignReport> report(String id);

  Future<PagedPage<Receipt>> receiptsPage({String? cursor});

  Future<Receipt> receipt(String id);

  /// The campaign Feed Sponsored or a Story Ad shows now, if any.
  Future<Campaign?> servedFor(AdPlacement placement);

  /// Why am I seeing this: plain reasons for one served ad.
  Future<List<String>> why(String serveId);

  /// Hides one served ad for good.
  Future<void> hide(String serveId, {String? reason});

  /// Reports a served ad to moderation.
  Future<void> reportAd(String serveId, {required String reason});

  /// The viewer's ad controls: whether ads may use who they follow and where
  /// they are.
  Future<AdControls> controls();

  Future<AdControls> setControls({bool? useFollows, bool? useLocation});

  /// An impression or a click for a served ad (a serve id counts once).
  Future<void> event(String serveId, {required bool click});
}

/// Overridden per entrypoint (di.dart).
final adsRepositoryProvider = Provider<AdsRepository>(
  (ref) => throw UnimplementedError(
    'adsRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
