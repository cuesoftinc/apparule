import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens the provider's hosted test checkout for [checkout] (when it has a
/// page) and asks the engine until the order is paid, or until [timeout]
/// passes. Answers the paid order with its tickets, or null when it was not
/// paid in time or the page did not open.
Future<TicketVerification?> runTicketCheckout(
  EventRepository repo,
  TicketCheckout checkout, {
  Duration timeout = const Duration(minutes: 10),
  Duration interval = const Duration(seconds: 3),
  Future<bool> Function(Uri url)? open,
}) async {
  final url = checkout.url;
  if (url != null) {
    final opened = await (open ?? _openExternal)(Uri.parse(url));
    if (!opened) return null;
  }
  final deadline = DateTime.now().add(timeout);
  while (true) {
    final verified = await repo.verifyPayment(
      checkout.order.id,
      reference: checkout.order.reference,
    );
    if (verified.order.status == TicketOrderStatus.paid) return verified;
    if (verified.order.status == TicketOrderStatus.failed) return null;
    if (DateTime.now().isAfter(deadline)) return null;
    await Future<void>.delayed(interval);
  }
}

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);
