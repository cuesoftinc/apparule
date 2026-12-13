import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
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
