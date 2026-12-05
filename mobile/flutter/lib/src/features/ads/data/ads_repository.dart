import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ads: campaigns, estimates, submitting and paying, pause and end,
/// receipts, and the ad served into a placement.
abstract class AdsRepository {
  /// The viewer's campaigns, newest first; [status] limits to one.
  Future<List<Campaign>> campaigns({CampaignStatus? status});

  Future<Campaign> campaign(String id);

  /// The reach for a budget over [days]; below the rate card minimum it
  /// says so.
  Future<Estimate> estimate({
    required int budgetMinor,
    required String currency,
    required int days,
  });

  /// Submits a creative for review; a deterministic check approves or
  /// rejects it.
  Future<Campaign> submit({
    required Creative creative,
    required String name,
    required int budgetMinor,
    required String currency,
  });

  /// Pays a budget for [id].
  Future<Receipt> pay(String id);

  Future<Campaign> pause(String id);

  Future<Campaign> resume(String id);

  Future<Campaign> end(String id);

  Future<Campaign> addBudget(String id, int extraMinor);

  Future<List<Receipt>> receipts();

  /// The campaign Feed Sponsored or a Story Ad shows now, if any.
  Future<Campaign?> servedFor(AdPlacement placement);
}

/// Overridden per entrypoint (di.dart).
final adsRepositoryProvider = Provider<AdsRepository>(
  (ref) => throw UnimplementedError(
    'adsRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
