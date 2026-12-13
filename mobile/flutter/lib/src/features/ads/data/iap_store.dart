import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

/// Whether this run is the iPhone or iPad app, where a promotion is paid with
/// the App Store (Apple guideline 3.1.1). Not the web, even on iOS Safari.
bool get isIosApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// An App Store product as the store prices it for this device.
@immutable
class IapProduct {
  const IapProduct({required this.id, required this.price});

  final String id;

  /// The localized price the App Store shows ("$24.99", "24,99 €"); never
  /// a figure of ours.
  final String price;
}

/// What the store says about one transaction.
enum IapStatus { purchased, restored, pending, canceled, failed }

/// One transaction update from the store.
@immutable
class IapPurchase {
  const IapPurchase({
    required this.productId,
    required this.status,
    this.signedTransaction = '',
    this.transactionId,
    this.message,
    this.handle,
  });

  final String productId;
  final IapStatus status;

  /// The StoreKit 2 transaction as a signed JWS: what the server verifies.
  final String signedTransaction;
  final String? transactionId;
  final String? message;

  /// The store's own object, handed back to [IapStore.finish].
  final Object? handle;
}

/// The App Store seam: the products and prices, a purchase carrying the
/// charge's account token, the transaction updates, and finishing a
/// transaction. `IapStoreStoreKit` wraps the `in_app_purchase` plugin
/// (StoreKit 2); `IapStoreFake` serves the dev flavor and tests.
abstract class IapStore {
  /// Whether this device may make purchases now.
  Future<bool> available();

  /// The prices of [ids]; a product the store does not know is left out.
  Future<List<IapProduct>> products(Set<String> ids);

  /// Starts the purchase of [productId], tied to the charge by
  /// [accountToken]. The result arrives on [purchases].
  Future<void> buy({required String productId, required String accountToken});

  /// Transaction updates: new purchases, ones still unfinished from earlier
  /// runs, and restored ones. Starts the store's transaction observer.
  Stream<IapPurchase> get purchases;

  /// Tells the store the purchase was delivered. Called only once the server
  /// has confirmed it, so an unconfirmed one comes back at the next launch.
  Future<void> finish(IapPurchase purchase);
}

/// StoreKit 2 through the `in_app_purchase` plugin.
class IapStoreStoreKit implements IapStore {
  IapStoreStoreKit({InAppPurchase? plugin})
    : _plugin = plugin ?? InAppPurchase.instance;

  final InAppPurchase _plugin;
  final Map<String, ProductDetails> _details = <String, ProductDetails>{};
  Stream<IapPurchase>? _purchases;

  @override
  Future<bool> available() => _plugin.isAvailable();

  @override
  Future<List<IapProduct>> products(Set<String> ids) async {
    final response = await _plugin.queryProductDetails(ids);
    if (response.error != null) {
      throw StateError(response.error!.message);
    }
    for (final d in response.productDetails) {
      _details[d.id] = d;
    }
    return <IapProduct>[
      for (final d in response.productDetails)
        IapProduct(id: d.id, price: d.price),
    ];
  }

  @override
  Future<void> buy({
    required String productId,
    required String accountToken,
  }) async {
    final details =
        _details[productId] ??
        (await _plugin.queryProductDetails(<String>{
          productId,
        })).productDetails.firstOrNull;
    if (details == null) throw StateError('unknown product $productId');
    _details[productId] = details;
    // The store hands the token back on the signed transaction, which is what
    // ties Apple's transaction to this charge on the server.
    await _plugin.buyConsumable(
      purchaseParam: PurchaseParam(
        productDetails: details,
        applicationUserName: accountToken,
      ),
    );
  }

  @override
  Stream<IapPurchase> get purchases => _purchases ??= _plugin.purchaseStream
      .expand((batch) => batch.map(_convert))
      .asBroadcastStream();

  @override
  Future<void> finish(IapPurchase purchase) {
    final handle = purchase.handle;
    return handle is PurchaseDetails
        ? _plugin.completePurchase(handle)
        : Future<void>.value();
  }

  static IapPurchase _convert(PurchaseDetails d) => IapPurchase(
    productId: d.productID,
    status: switch (d.status) {
      PurchaseStatus.purchased => IapStatus.purchased,
      PurchaseStatus.restored => IapStatus.restored,
      PurchaseStatus.pending => IapStatus.pending,
      PurchaseStatus.canceled => IapStatus.canceled,
      PurchaseStatus.error => IapStatus.failed,
    },
    signedTransaction: d.verificationData.serverVerificationData,
    transactionId: d.purchaseID,
    message: d.error?.message,
    handle: d,
  );
}

/// The App Store. Overridden with `IapStoreFake` in the dev flavor and tests.
final Provider<IapStore> iapStoreProvider = Provider<IapStore>(
  (ref) => IapStoreStoreKit(),
);

/// Whether a promotion is paid with the App Store in this run. Tests override
/// it to drive the iOS path on any host.
final Provider<bool> iapActiveProvider = Provider<bool>((ref) => isIosApp);
