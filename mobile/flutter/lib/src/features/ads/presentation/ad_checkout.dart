import 'dart:async';

import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/iap_delivery.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/iap_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the provider's hosted checkout for [checkout] (when it has a page)
/// and asks the engine until the payment settles, or until [timeout] passes.
/// Answers whether the payment settled.
///
/// Stripe and Paystack both settle through a webhook or a verify; the engine's
/// verify call settles it from the provider's own answer, so polling it is
/// the way the app learns the result.
Future<bool> runAdCheckout(
  AdsRepository repo,
  AdCheckout checkout, {
  Duration timeout = const Duration(minutes: 10),
  Duration interval = const Duration(seconds: 3),
  Future<bool> Function(Uri url)? open,
}) async {
  final url = checkout.url;
  if (url != null) {
    final opened = await (open ?? _openExternal)(Uri.parse(url));
    if (!opened) return false;
  }
  final deadline = DateTime.now().add(timeout);
  while (true) {
    final state = await repo.verifyPayment(
      checkout.campaign.id,
      checkout.reference,
    );
    if (state == AdPaymentState.settled) return true;
    if (DateTime.now().isAfter(deadline)) return false;
    await Future<void>.delayed(interval);
  }
}

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Pays [checkout] with the App Store (iOS, [AdCheckout.paidWithApple]): the
/// system payment sheet buys the tier's product with the charge's account
/// token; [delivery] sends the signed transaction to the server and finishes
/// it only once the budget is credited. Answers how it ended; a purchase
/// waiting for approval or for the server ([IapEnd.pending]) is left
/// unfinished and completes at the next launch.
Future<IapEnd> runAppleCheckout(
  IapStore store,
  IapDelivery delivery,
  AdCheckout checkout, {
  Duration timeout = const Duration(minutes: 5),
}) async {
  final product = checkout.productId;
  final token = checkout.appAccountToken;
  if (product == null || token == null) return IapEnd.failed;
  delivery.start();
  final done = Completer<IapEnd>();
  final sub = delivery.outcomes.listen((o) {
    if (o.productId != product || done.isCompleted) return;
    // A purchase left over from an earlier charge settles on its own; only
    // this checkout's reference ends this wait.
    if (o.end == IapEnd.settled && o.reference != checkout.reference) return;
    done.complete(o.end);
  });
  try {
    if (!await store.available()) return IapEnd.failed;
    await store.buy(productId: product, accountToken: token);
    return await done.future.timeout(timeout, onTimeout: () => IapEnd.pending);
  } on Object {
    return IapEnd.failed;
  } finally {
    await sub.cancel();
  }
}

/// How a payment ended, for the screen that asked for it.
enum AdPay {
  /// The budget is credited.
  paid,

  /// No confirmation came: try again.
  notReceived,

  /// The buyer closed the App Store sheet: back to the button, no message.
  cancelled,

  /// The App Store or the server has not confirmed yet; the purchase
  /// completes by itself.
  waiting,
}

/// Pays [checkout] the way its provider takes it: the App Store sheet on
/// iOS ([AdCheckout.paidWithApple]), the hosted page everywhere else.
Future<AdPay> payAdCheckout(WidgetRef ref, AdCheckout checkout) async {
  if (checkout.paidWithApple) {
    final end = await runAppleCheckout(
      ref.read(iapStoreProvider),
      ref.read(iapDeliveryProvider),
      checkout,
    );
    return switch (end) {
      IapEnd.settled => AdPay.paid,
      IapEnd.cancelled => AdPay.cancelled,
      IapEnd.pending => AdPay.waiting,
      IapEnd.failed => AdPay.notReceived,
    };
  }
  final paid = await runAdCheckout(ref.read(adsRepositoryProvider), checkout);
  return paid ? AdPay.paid : AdPay.notReceived;
}
