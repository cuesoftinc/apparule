import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/features/orders/domain/order.dart';

/// The timeline row for an event the due-date sweep records between
/// statuses; null for every other kind.
String? clockEventLabel(AppLocalizations l10n, String kind) => switch (kind) {
  'due_reminder' => l10n.timelineDueDateReached,
  'due_reminder_7' => l10n.timelineOneWeekOverdue,
  'refund_open' => l10n.timelineRefundOpened,
  _ => null,
};

/// What an order 14 days past its due date says to the viewer: the shopper
/// may ask for a refund, the designer is told so. Null while no refund is
/// open.
({String title, String body})? refundNotice(
  AppLocalizations l10n,
  Order order,
) {
  if (!order.refundOpen) return null;
  return order.viewerRole == OrderRole.customer
      ? (
          title: l10n.refundAvailableTitle,
          body: l10n.refundAvailableLine(order.designer.username),
        )
      : (
          title: l10n.refundOpenTitle,
          body: l10n.refundOpenLine(order.customer.username),
        );
}
