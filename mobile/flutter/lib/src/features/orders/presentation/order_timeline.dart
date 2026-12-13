import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/order_clock_copy.dart';
import 'package:material_ui/material_ui.dart';

/// MI-14 — the vertical event timeline over the [TimelineStep] ladder (D41):
/// done dots in success, the current event on the accent gradient with the
/// §4 pulse, the next happy-path steps pending (hollow), and
/// declined/disputed/refunded/cancelled events on the terminal-error rung —
/// never a green ✓ (web OrderDetailView ERROR_KINDS parity). The phone and
/// the iPad draw the same steps; [pad] is the iPad's wording, its dim pending
/// steps and its current-dot rule for a settled error event.
class OrderTimeline extends StatelessWidget {
  const OrderTimeline({required this.order, this.pad = false, super.key});

  final Order order;
  final bool pad;

  static const List<OrderStatus> _happyPath = <OrderStatus>[
    OrderStatus.requested,
    OrderStatus.quoted,
    OrderStatus.paid,
    OrderStatus.inProgress,
    OrderStatus.shipped,
    OrderStatus.delivered,
  ];

  /// Event kinds that wear the terminal-error dot (web ERROR_KINDS).
  static const Set<String> _errorKinds = <String>{
    'declined',
    'disputed',
    'refunded',
    'cancelled',
  };

  /// Statuses whose latest event is settled: `done`, not `current` (web
  /// TERMINAL; disputed stays `current`, it can still move).
  static const Set<OrderStatus> _terminal = <OrderStatus>{
    OrderStatus.delivered,
    OrderStatus.refunded,
    OrderStatus.declined,
    OrderStatus.cancelled,
  };

  TimelineDotState _dotOf(OrderEvent event, {required bool lastEvent}) {
    if (!lastEvent) {
      return pad || !_errorKinds.contains(event.kind)
          ? TimelineDotState.done
          : TimelineDotState.terminalError;
    }
    if (_errorKinds.contains(event.kind)) {
      if (!pad) return TimelineDotState.terminalError;
      if (order.status != OrderStatus.disputed) return TimelineDotState.current;
    }
    return _terminal.contains(order.status)
        ? TimelineDotState.done
        : TimelineDotState.current;
  }

  String _labelOf(BuildContext context, String kind, {OrderEvent? event}) {
    final l10n = context.l10n;
    return switch (kind) {
      'requested' => l10n.timelineRequested,
      'quoted' =>
        pad
            ? l10n.padTimelineQuoted
            : event == null || order.quoteCents == null
            ? l10n.timelineQuotedPending
            : l10n.timelineQuoted(
                formatMoney(order.quoteCents!, currency: order.currency),
              ),
      'paid' => pad ? l10n.padTimelinePaid : l10n.timelinePaid,
      'in_progress' =>
        pad ? l10n.padTimelineInProgress : l10n.timelineInProgress,
      'shipped' =>
        !pad && event != null && order.tracking != null
            ? l10n.timelineShippedTracking(order.tracking!)
            : l10n.timelineShipped,
      'delivered' => l10n.timelineDelivered,
      'disputed' => pad ? l10n.padTimelineDisputed : l10n.timelineDisputed,
      'declined' => l10n.timelineDeclined,
      'refunded' => l10n.timelineRefunded,
      'cancelled' => l10n.timelineCancelled,
      final other => clockEventLabel(l10n, other) ?? other,
    };
  }

  /// The steps still to come: the next one on the phone, all of them on the
  /// iPad.
  List<OrderStatus> _pending() {
    final index = _happyPath.indexOf(order.status);
    if (index < 0 || index == _happyPath.length - 1) {
      return const <OrderStatus>[];
    }
    final rest = _happyPath.sublist(index + 1);
    return pad ? rest : rest.take(1).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final events = order.events;
    final pending = _pending();
    return Column(
      children: <Widget>[
        for (final (i, event) in events.indexed)
          TimelineStep(
            state: _dotOf(event, lastEvent: i == events.length - 1),
            label: _labelOf(context, event.kind, event: event),
            caption: formatDateClock(event.createdAt),
            strong: i == events.length - 1,
            last: i == events.length - 1 && pending.isEmpty,
          ),
        for (final (i, status) in pending.indexed)
          TimelineStep(
            state: TimelineDotState.upcoming,
            label: _labelOf(context, status.wireName),
            caption: l10n.timelinePending,
            last: i == pending.length - 1,
            dim: pad,
          ),
      ],
    );
  }
}
