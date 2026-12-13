import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';

/// When a shipped order confirms itself: from the carrier's delivery when it
/// reported one, else from shipping (web `releaseWhen` parity).
String releaseWhen(AppLocalizations l10n, Order order) {
  final at = order.autoReleaseAt;
  if (order.shipping?.status == ShipmentStatus.delivered && at != null) {
    return l10n.releaseWhenCarrierDelivered(formatMonthDay(at.toLocal()));
  }
  return l10n.releaseWhenAfterShipping;
}

/// What a partial refund or a card dispute did to the payment; null when
/// neither touched it (web `settlementNote` parity).
({String title, String body, bool alert})? settlementNotice(
  AppLocalizations l10n,
  Order order,
) {
  final payment = order.payment;
  if (payment == null) return null;
  final customer = order.viewerRole == OrderRole.customer;
  switch (payment.chargeback) {
    case PaymentChargeback.open:
      return (
        title: l10n.settlementTitle,
        body: customer
            ? l10n.settlementDisputeOpenCustomer
            : l10n.settlementDisputeOpenDesigner,
        alert: true,
      );
    case PaymentChargeback.lost:
      return (
        title: l10n.settlementTitle,
        body: customer
            ? l10n.settlementDisputeLostCustomer
            : l10n.settlementDisputeLostDesigner,
        alert: false,
      );
    case PaymentChargeback.won:
      return (
        title: l10n.settlementTitle,
        body: l10n.settlementDisputeWon,
        alert: false,
      );
    case null:
      break;
  }
  if (payment.refundedCents > 0 && order.status != OrderStatus.refunded) {
    final amount = formatMoney(payment.refundedCents, currency: order.currency);
    return (
      title: l10n.settlementTitle,
      body: customer
          ? l10n.settlementRefundCustomer(amount)
          : l10n.settlementRefundDesigner(amount, order.customer.username),
      alert: false,
    );
  }
  return null;
}
