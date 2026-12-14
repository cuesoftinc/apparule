import 'dart:async';

import 'package:apparule/src/features/ads/data/iap_store.dart';

/// A scripted store: the sample prices, a purchase that succeeds unless told
/// otherwise, and a record of what was finished. Serves the dev flavor and
/// the tests.
class IapStoreFake implements IapStore {
  IapStoreFake({
    Map<String, String>? prices,
    this.isAvailable = true,
    this.outcome = IapStatus.purchased,
  }) : prices = prices ?? _samplePrices;

  static const Map<String, String> _samplePrices = <String, String>{
    'io.cuesoft.apparule.promo.tier1': r'$14.99',
    'io.cuesoft.apparule.promo.tier2': r'$24.99',
    'io.cuesoft.apparule.promo.tier3': r'$49.99',
    'io.cuesoft.apparule.promo.tier4': r'$99.99',
    'io.cuesoft.apparule.promo.tier5': r'$249.99',
    'io.cuesoft.apparule.promo.tier6': r'$499.99',
  };

  final Map<String, String> prices;
  bool isAvailable;

  /// What the next purchase ends as.
  IapStatus outcome;

  /// The purchases started, newest last: product id and account token.
  final List<({String productId, String accountToken})> bought =
      <({String productId, String accountToken})>[];

  /// The purchases the app finished.
  final List<IapPurchase> finished = <IapPurchase>[];

  final StreamController<IapPurchase> _updates =
      StreamController<IapPurchase>.broadcast();
  int _serial = 0;

  /// Delivers [purchase] as the store would (an unfinished one from an
  /// earlier run, a restored one, a pending approval).
  void emit(IapPurchase purchase) => _updates.add(purchase);

  @override
  Future<bool> available() async => isAvailable;

  @override
  Future<List<IapProduct>> products(Set<String> ids) async => <IapProduct>[
    for (final id in ids)
      if (prices[id] != null) IapProduct(id: id, price: prices[id]!),
  ];

  @override
  Future<void> buy({
    required String productId,
    required String accountToken,
  }) async {
    bought.add((productId: productId, accountToken: accountToken));
    final n = ++_serial;
    // The store answers after the sheet closes, never inside the call.
    unawaited(
      Future<void>.delayed(Duration.zero, () {
        _updates.add(
          IapPurchase(
            productId: productId,
            status: outcome,
            signedTransaction: outcome == IapStatus.purchased
                ? 'signed.$productId.$accountToken.$n'
                : '',
            transactionId: '2000000$n',
            message: outcome == IapStatus.failed ? 'The store said no' : null,
          ),
        );
      }),
    );
  }

  @override
  Stream<IapPurchase> get purchases => _updates.stream;

  @override
  Future<void> finish(IapPurchase purchase) async => finished.add(purchase);
}
