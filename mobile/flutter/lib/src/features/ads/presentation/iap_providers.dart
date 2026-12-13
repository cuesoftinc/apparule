import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_delivery.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One tier as the App Store prices it on this device.
@immutable
class IapOffer {
  const IapOffer({
    required this.tier,
    required this.price,
    required this.currency,
  });

  final IapTier tier;

  /// The currency the server prices the tier's budget in.
  final String currency;

  /// The App Store's own localized price string; never a figure of ours.
  final String price;

  int get budgetMinor => tier.budgetMinor;
  String get productId => tier.productId;
}

/// The tiers an iOS build can sell now: the ones the server lists that the
/// store prices here. Empty when the store or the server has none.
@immutable
class IapOffers {
  const IapOffers(this.offers);

  static const IapOffers none = IapOffers(<IapOffer>[]);

  final List<IapOffer> offers;

  bool get isEmpty => offers.isEmpty;

  IapOffer? forBudget(int budgetMinor) =>
      offers.where((o) => o.budgetMinor == budgetMinor).firstOrNull;
}

/// Delivers store purchases to the server (see [IapDelivery]). Started where
/// the app signs in on iOS, so an unfinished purchase is finished at launch.
final Provider<IapDelivery> iapDeliveryProvider = Provider<IapDelivery>((ref) {
  final delivery = IapDelivery(
    store: ref.watch(iapStoreProvider),
    repo: ref.watch(adsRepositoryProvider),
  )..start();
  ref.onDispose(delivery.dispose);
  return delivery;
});

/// The offers on this device. Off (empty) outside the iOS app.
final FutureProvider<IapOffers> iapOffersProvider =
    FutureProvider.autoDispose<IapOffers>((ref) async {
      if (!ref.watch(iapActiveProvider)) return IapOffers.none;
      final store = ref.watch(iapStoreProvider);
      final catalog = await ref.watch(adsRepositoryProvider).iapProducts();
      if (!catalog.available || !await store.available()) {
        return IapOffers.none;
      }
      final priced = <String, String>{
        for (final p in await store.products(<String>{
          for (final t in catalog.tiers) t.productId,
        }))
          p.id: p.price,
      };
      return IapOffers(<IapOffer>[
        for (final t in catalog.tiers)
          if (priced[t.productId] != null)
            IapOffer(
              tier: t,
              price: priced[t.productId]!,
              currency: catalog.currency,
            ),
      ]);
    });
