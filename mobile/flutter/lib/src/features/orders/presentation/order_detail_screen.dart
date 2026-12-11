import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:apparule/src/core/ui/payment_box.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/trailing_cap.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/domain/shipping.dart';
import 'package:apparule/src/features/orders/presentation/order_action_sheets.dart';
import 'package:apparule/src/features/orders/presentation/order_clock_copy.dart';
import 'package:apparule/src/features/orders/presentation/order_currency_note.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_view_model.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/features/orders/presentation/shipping_edit_sheets.dart';
import 'package:apparule/src/features/orders/presentation/shipping_widgets.dart';
import 'package:apparule/src/features/reviews/presentation/order_review_section.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// C8 detail (pages.md B3): outfit summary · timeline (MI-14, the
/// TimelineConnector ladder with the terminal-error rung) · measurement
/// snapshot (immutable) · payment box (MI-15: paying state + just-paid
/// escrow explainer) · role-scoped actions (danger ladder: quiet-danger
/// rows, armed sheet confirms, every transition through `runAction`) ·
/// thread (MI-17 typing hold-back, MI-18 optimistic send) with composer.
class OrderDetailScreen extends ConsumerWidget {
  const OrderDetailScreen({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windowClass = context.windowClass;
    if (hasOrderPanes(context)) return OrdersSplit(openId: orderId);
    if (windowClass.hasRail) return OrderDetailPad(orderId: orderId);
    final state = ref.watch(orderDetailViewModelProvider(orderId));

    return AppScreen(
      title: state.value?.order.post.caption ?? '',
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          // Deep-linked (push notification) with an empty stack.
          const OrdersRoute().go(context);
        }
      },
      backLabel: context.l10n.screenBackLabel,
      body: switch (state) {
        AsyncData(:final value) => _OrderDetailBody(state: value),
        AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
          EmptyStateBody(
            kind: EmptyStateKind.orderUnavailable,
            onCta: () => const OrdersRoute().go(context),
            padding: const EdgeInsets.only(bottom: kHomeIndicatorZone),
          ),
        AsyncError() => AppLoadFailed(
          message: context.l10n.screenLoadFailed,
          retryLabel: context.l10n.screenRetry,
          onRetry: () => ref.invalidate(orderDetailViewModelProvider(orderId)),
        ),
        _ => const _OrderDetailSkeleton(),
      },
    );
  }
}

/// The loading state in the loaded layout: summary, timeline, snapshot.
class _OrderDetailSkeleton extends StatelessWidget {
  const _OrderDetailSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.fromLTRB(
          AppSpaceTokens.s20,
          AppSpaceTokens.s12,
          AppSpaceTokens.s20,
          AppSpaceTokens.s24,
        ),
      ),
      children: const <Widget>[
        AppBone(height: 80),
        SizedBox(height: AppSpaceTokens.s16),
        AppBone(height: 20, width: 140),
        SizedBox(height: AppSpaceTokens.s12),
        AppBone(height: 40),
        SizedBox(height: AppSpaceTokens.s8),
        AppBone(height: 40),
        SizedBox(height: AppSpaceTokens.s16),
        AppBone(height: 140),
      ],
    );
  }
}

class _OrderDetailBody extends ConsumerStatefulWidget {
  const _OrderDetailBody({required this.state});

  final OrderDetailState state;

  @override
  ConsumerState<_OrderDetailBody> createState() => _OrderDetailBodyState();
}

class _OrderDetailBodyState extends ConsumerState<_OrderDetailBody> {
  /// D42: the payment box's "View dispute" / "Respond to dispute" CTA
  /// scrolls the dispute section on stage.
  final GlobalKey _disputeSectionKey = GlobalKey();

  /// R48: the deployment has no carrier, so the order pays without shipping.
  bool _shippingOff = false;

  Order get _order => widget.state.order;

  OrderDetailViewModel get _viewModel =>
      ref.read(orderDetailViewModelProvider(_order.id).notifier);

  /// D06/D42: the quiet payment-box CTA per state — requote for the
  /// quoted designer, payout detail for the released designer, and the
  /// dispute section for the frozen box.
  Future<void> _onPaymentAction(PaymentBoxState paymentState) async {
    switch (paymentState) {
      case PaymentBoxState.quoted:
        await _requote();
      case PaymentBoxState.released:
        await const EarningsRoute().push<void>(context);
      case PaymentBoxState.disputeFrozen:
        if (_disputeSectionKey.currentContext case final target?) {
          await Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 200),
          );
        }
      case PaymentBoxState.paying ||
          PaymentBoxState.escrowHeld ||
          PaymentBoxState.refunded:
        break; // No quiet CTA in these states.
    }
  }

  /// D06: requote while quoted — the sheet opens prefilled with the
  /// current amount and `quote()` replaces it without a transition
  /// (flows/designer.md §2; web "Edit quote" parity).
  Future<void> _requote() async {
    final result = await showQuoteSheet(
      context,
      suggestedCents: _order.quoteCents ?? _order.budgetCents,
      currency: _order.currency,
    );
    if (result != null && mounted) {
      await runAction(
        context,
        () => _viewModel.sendQuote(result.$1, dueAt: result.$2),
      );
    }
  }

  /// The designer corrects the parcel and the customs lines until the label
  /// is on its way.
  static bool _shippingEditable(Order order) {
    const shipment = <ShipmentStatus>{
      ShipmentStatus.quoted,
      ShipmentStatus.selected,
      ShipmentStatus.labelCreated,
    };
    const statuses = <OrderStatus>{
      OrderStatus.requested,
      OrderStatus.quoted,
      OrderStatus.paid,
      OrderStatus.inProgress,
    };
    final shipping = order.shipping;
    return shipping != null &&
        shipment.contains(shipping.status) &&
        statuses.contains(order.status);
  }

  Future<void> _editParcel() async {
    final parcel = _order.shipping?.parcel;
    if (parcel == null) return;
    final garments = await ref.read(orderRepositoryProvider).shippingGarments();
    if (!mounted) return;
    await showParcelSheet(
      context,
      parcel: parcel,
      garments: garments,
      onSave: _viewModel.setShippingParcel,
    );
  }

  Future<void> _editCustoms() async {
    final shipping = _order.shipping;
    if (shipping == null) return;
    final garments = await ref.read(orderRepositoryProvider).shippingGarments();
    if (!mounted) return;
    await showCustomsSheet(
      context,
      items: shipping.customs,
      currency: _order.currency,
      garments: garments,
      onSave: _viewModel.setShippingCustoms,
    );
  }

  /// The shopper corrects the delivery address a country rejected.
  Future<void> _fixAddress() async {
    final l10n = context.l10n;
    final d = _order.delivery;
    await showAddressSheet(
      context,
      title: l10n.shippingDeliverySheetTitle,
      contactLabel: l10n.requestRecipientName,
      footer: l10n.requestDeliveryFooter,
      initial: d == null
          ? null
          : ShippingAddress(
              name: d.recipientName,
              phone: d.phone,
              line1: d.line1,
              city: d.city,
              state: d.state,
              postalCode: d.postalCode,
              country: d.country,
            ),
      onSave: (a) async {
        await _viewModel.updateDelivery(
          DeliveryAddress(
            recipientName: a.name,
            phone: a.phone,
            line1: a.line1,
            city: a.city,
            state: a.state,
            postalCode: a.postalCode,
            country: a.country,
          ),
        );
        return a;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final order = state.order;
    // A quoted order pays once its shipping is chosen, unless the
    // deployment has no carrier.
    final needsShipping =
        order.viewerRole == OrderRole.customer &&
        order.status == OrderStatus.quoted &&
        !_shippingOff;
    final shippingChosen = order.shipping?.selected != null;
    final paymentState = state.paying
        ? PaymentBoxState.paying
        : _paymentStateOf(order);

    return Column(
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: appScrollPadding(
              context,
              const EdgeInsets.fromLTRB(
                AppSpaceTokens.s20,
                AppSpaceTokens.s12,
                AppSpaceTokens.s20,
                AppSpaceTokens.s24,
              ),
            ),
            children: <Widget>[
              _SummaryCard(order: order),
              const SizedBox(height: AppSpaceTokens.s16),
              _Timeline(order: order),
              if (order.shipping?.trackingNumber != null) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                AppSectionLabel(context.l10n.trackingHeading),
                const SizedBox(height: AppSpaceTokens.s12),
                TrackingTimeline(shipping: order.shipping!),
              ],
              if (order.viewerRole == OrderRole.designer &&
                  order.shipping?.labelUrl != null) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                ShippingDocuments(shipping: order.shipping!),
              ],
              if (needsShipping) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                ShippingSection(
                  order: order,
                  onQuote: _viewModel.quoteShipping,
                  onSelect: _viewModel.selectShipping,
                  onFixAddress: _fixAddress,
                  onOff: () {
                    if (mounted) setState(() => _shippingOff = true);
                  },
                ),
              ],
              if (order.viewerRole == OrderRole.designer &&
                  const <OrderStatus>{
                    OrderStatus.requested,
                    OrderStatus.quoted,
                    OrderStatus.paid,
                    OrderStatus.inProgress,
                  }.contains(order.status)) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                const PickupAddressCard(),
              ],
              if (order.viewerRole == OrderRole.designer &&
                  order.shipping != null) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                ShippingDetails(
                  order: order,
                  onEditParcel: _shippingEditable(order)
                      ? () => unawaited(_editParcel())
                      : null,
                  onEditCustoms: _shippingEditable(order)
                      ? () => unawaited(_editCustoms())
                      : null,
                ),
              ],
              if (paymentState case final paymentState?) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                if (paymentState == PaymentBoxState.quoted &&
                    order.viewerRole == OrderRole.customer &&
                    order.quoteCents != null)
                  OrderCurrencyNote(
                    cents: order.quoteCents!,
                    currency: order.currency,
                    showConverted: false,
                    showCharge: true,
                  ),
                PaymentBox(
                  state: paymentState,
                  role: order.viewerRole == OrderRole.designer
                      ? PaymentRole.designer
                      : PaymentRole.customer,
                  quoteCents:
                      (order.quoteCents ?? 0) +
                      (order.viewerRole == OrderRole.customer &&
                              order.status == OrderStatus.quoted
                          ? (order.shipping?.selected?.totalCents ?? 0)
                          : 0),
                  currency: order.currency,
                  // MI-15 (D64): the explainer expands on the just-paid
                  // moment only — never on every re-entry to a paid order.
                  showEscrowExplainer:
                      state.justPaid &&
                      paymentState == PaymentBoxState.escrowHeld &&
                      order.viewerRole == OrderRole.customer,
                  onPay:
                      order.viewerRole == OrderRole.customer &&
                          !(needsShipping && !shippingChosen)
                      ? () => unawaited(
                          runAction(
                            context,
                            _viewModel.pay,
                            failureText: context.l10n.payFailedToast,
                          ),
                        )
                      : null,
                  onAction: (_) => unawaited(_onPaymentAction(paymentState)),
                ),
              ],
              const SizedBox(height: AppSpaceTokens.s16),
              _SnapshotCard(order: order),
              // D43: the decline reason / open dispute surface to the
              // counterparty (web OrderDetailView parity).
              if (order.declineReason case final reason?) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                _DeclinedNote(reason: reason, note: order.declineNote),
              ],
              if (order.dispute case final dispute?) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                _DisputeNote(key: _disputeSectionKey, dispute: dispute),
              ],
              if (refundNotice(context.l10n, order)
                  case final notice?) ...<Widget>[
                const SizedBox(height: AppSpaceTokens.s16),
                AppBannerRow(
                  title: notice.title,
                  message: notice.body,
                  icon: AppIcons.alertCircle,
                  tone: BannerTone.warn,
                ),
              ],
              const SizedBox(height: AppSpaceTokens.s16),
              _Actions(order: order, viewModel: _viewModel),
              OrderReviewSection(order: order),
              if (state.messages.isNotEmpty)
                const SizedBox(height: AppSpaceTokens.s8),
              for (final entry in state.messages)
                _MessageBubble(
                  entry: entry,
                  onRetry: entry.sendState == ThreadSendState.failed
                      ? () =>
                            unawaited(_viewModel.retryMessage(entry.message.id))
                      : null,
                ),
              // MI-17 (D13): the counterparty "responding…" pulse while
              // the scripted reply is held back.
              if (state.typing)
                const Padding(
                  padding: EdgeInsets.only(top: AppSpaceTokens.s12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TypingBubble(),
                  ),
                ),
            ],
          ),
        ),
        // Threads stay open from `requested` until 30 days after the
        // terminal state (order-lifecycle.md §5) — every seeded terminal
        // order sits inside that window.
        _Composer(order: order, viewModel: _viewModel),
      ],
    );
  }

  /// Order state → MI-15 payment box cell; null renders no box
  /// (requested/declined/cancelled — nothing moved yet).
  static PaymentBoxState? _paymentStateOf(Order order) {
    if (order.status == OrderStatus.quoted && order.quoteCents != null) {
      return PaymentBoxState.quoted;
    }
    return switch (order.payment?.state) {
      PaymentState.held when order.status == OrderStatus.disputed =>
        PaymentBoxState.disputeFrozen,
      PaymentState.held => PaymentBoxState.escrowHeld,
      PaymentState.released => PaymentBoxState.released,
      PaymentState.refunded => PaymentBoxState.refunded,
      null => null,
    };
  }
}

/// D43 — "Declined: {reason}" (plus the designer's optional note when one
/// was left) so the customer sees WHY, not just a bare pill.
class _DeclinedNote extends StatelessWidget {
  const _DeclinedNote({required this.reason, this.note});

  final DeclineReason reason;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          l10n.orderDeclinedReason(declineReasonLabel(context, reason)),
          style: typography.body.copyWith(color: colors.textSecondary),
        ),
        if (note case final note?) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s4),
          Text(
            '“$note”',
            style: typography.body.copyWith(color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// D43 — the open dispute's reason + detail (web parity: "Dispute open
/// ({reason}) — {detail}. Support resolves disputes…").
class _DisputeNote extends StatelessWidget {
  const _DisputeNote({required this.dispute, super.key});

  final OrderDispute dispute;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final detail = dispute.detail;
    return Text(
      l10n.orderDisputeOpen(
        disputeReasonLabel(context, dispute.reason),
        // The web template strips any trailing period — its own sentence
        // punctuation follows.
        detail == null ? '' : ' — ${detail.replaceAll(RegExp(r'\.$'), '')}',
      ),
      style: typography.body.copyWith(color: colors.textSecondary),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    // The counterparty reference navigates to their C9 profile (web
    // OrderDetailView parity: `/dashboard/{counterparty}` link).
    final counterpartyUsername = order.viewerRole == OrderRole.customer
        ? order.designer.username
        : order.customer.username;
    final counterparty = order.viewerRole == OrderRole.customer
        ? l10n.ordersDesignerLine(order.designer.username)
        : l10n.ordersCustomerLine(order.customer.username);

    return AppSurface(
      padding: const EdgeInsets.all(AppSpaceTokens.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(radii.md),
            child: Image(
              image: seedMediaImage(order.post.thumbUrl),
              width: 56,
              height: 56,
              fit: BoxFit.cover,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  order.post.caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpaceTokens.s2),
                AppPressable(
                  onPressed: () => PublicProfileRoute(
                    username: counterpartyUsername,
                  ).push<void>(context),
                  semanticLabel: context.l10n.feedViewProfile(
                    counterpartyUsername,
                  ),
                  excludeSemantics: true,
                  builder: (context, state) => Text(
                    counterparty,
                    style: typography.caption.copyWith(
                      color: state.hovered || state.pressed
                          ? colors.accentPressed
                          : colors.textSecondary,
                    ),
                  ),
                ),
                if (order.fabric.isNotEmpty ||
                    order.colour.isNotEmpty ||
                    order.targetDate != null) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s2),
                  Text(
                    <String>[
                      if (order.fabric.isNotEmpty) order.fabric,
                      if (order.colour.isNotEmpty) order.colour,
                      if (order.targetDate case final date?)
                        l10n.orderNeededBy(
                          DateFormat.yMMMd(
                            Localizations.localeOf(context).toLanguageTag(),
                          ).format(date),
                        ),
                    ].join(' · '),
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
                if (order.displayAmountCents case final amount?) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    formatMoney(amount, currency: order.currency),
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  OrderCurrencyNote(cents: amount, currency: order.currency),
                ],
              ],
            ),
          ),
          AppTrailingCap(child: StatusPill(status: statusPillOf(order.status))),
        ],
      ),
    );
  }
}

/// MI-14 — the vertical event timeline over the TimelineConnector ladder
/// (D41): done dots in success, the current event on the accent gradient
/// with the §4 pulse, connectors drawing 400ms, the next happy-path step
/// pending (hollow), and declined/disputed/refunded/cancelled events on
/// the terminal-error rung — never a green ✓ (web OrderDetailView
/// ERROR_KINDS parity).
class _Timeline extends StatelessWidget {
  const _Timeline({required this.order});

  final Order order;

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

  /// Statuses whose latest event is settled — `done`, not `current`
  /// (web TERMINAL; disputed stays `current`, it can still move).
  static const Set<OrderStatus> _terminal = <OrderStatus>{
    OrderStatus.delivered,
    OrderStatus.refunded,
    OrderStatus.declined,
    OrderStatus.cancelled,
  };

  /// The web dot mapping, verbatim: error kinds are terminal-error at any
  /// position; the last event is `current` unless the order is settled.
  TimelineDotState _dotOf(OrderEvent event, {required bool lastEvent}) {
    if (_errorKinds.contains(event.kind)) {
      return TimelineDotState.terminalError;
    }
    if (!lastEvent) return TimelineDotState.done;
    return _terminal.contains(order.status)
        ? TimelineDotState.done
        : TimelineDotState.current;
  }

  String _labelOf(BuildContext context, OrderEvent event) {
    final l10n = context.l10n;
    return switch (event.kind) {
      'requested' => l10n.timelineRequested,
      'quoted' =>
        order.quoteCents == null
            ? l10n.timelineQuotedPending
            : l10n.timelineQuoted(
                formatMoney(order.quoteCents!, currency: order.currency),
              ),
      'paid' => l10n.timelinePaid,
      'in_progress' => l10n.timelineInProgress,
      'shipped' =>
        order.tracking == null
            ? l10n.timelineShipped
            : l10n.timelineShippedTracking(order.tracking!),
      'delivered' => l10n.timelineDelivered,
      'disputed' => l10n.timelineDisputed,
      'declined' => l10n.timelineDeclined,
      'refunded' => l10n.timelineRefunded,
      'cancelled' => l10n.timelineCancelled,
      final other => clockEventLabel(l10n, other) ?? other,
    };
  }

  String? _pendingLabel(BuildContext context) {
    final l10n = context.l10n;
    final index = _happyPath.indexOf(order.status);
    if (index < 0 || index == _happyPath.length - 1) return null;
    return switch (_happyPath[index + 1]) {
      OrderStatus.quoted => l10n.timelineQuotedPending,
      OrderStatus.paid => l10n.timelinePaid,
      OrderStatus.inProgress => l10n.timelineInProgress,
      OrderStatus.shipped => l10n.timelineShipped,
      OrderStatus.delivered => l10n.timelineDelivered,
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final pending = _pendingLabel(context);

    Widget row({
      required TimelineDotState dot,
      required String label,
      required String meta,
      required bool last,
      bool emphasize = false,
    }) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // MI-14 (D41): the 400ms connector draw + current-dot pulse
            // live in the shared primitive.
            TimelineConnector(state: dot, last: last),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: AppSpaceTokens.s20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style:
                          (emphasize ? typography.bodyStrong : typography.body)
                              .copyWith(color: colors.textPrimary),
                    ),
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      meta,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: <Widget>[
        for (final (index, event) in order.events.indexed)
          row(
            dot: _dotOf(event, lastEvent: index == order.events.length - 1),
            label: _labelOf(context, event),
            meta: formatDateClock(event.createdAt),
            emphasize: index == order.events.length - 1,
            last: index == order.events.length - 1 && pending == null,
          ),
        if (pending != null)
          row(
            dot: TimelineDotState.upcoming,
            label: pending,
            meta: l10n.timelinePending,
            last: true,
          ),
      ],
    );
  }
}

/// The immutable measurement snapshot (order-lifecycle.md §1/§2: the
/// designer sees ONLY this frozen copy, and only inside this order).
class _SnapshotCard extends StatelessWidget {
  const _SnapshotCard({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    const tnum = <FontFeature>[FontFeature.tabularFigures()];

    return AppSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              Icon(LucideIcons.ruler, size: 18, color: colors.textSecondary),
              Expanded(
                child: Text(
                  l10n.orderSnapshotHeading,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          if (order.snapshot.measurements.isEmpty) ...<Widget>[
            Text(
              l10n.orderSnapshotEmpty,
              style: typography.body.copyWith(color: colors.textPrimary),
            ),
            Text(
              l10n.orderSnapshotEmptyDetail,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ] else ...<Widget>[
            for (final measurement in order.snapshot.measurements)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        humanizeMeasureName(measurement.name, context.l10n),
                        style: typography.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      formatCm(measurement.valueCm),
                      style: typography.bodyStrong.copyWith(
                        color: colors.textPrimary,
                        fontFeatures: tnum,
                      ),
                    ),
                  ],
                ),
              ),
            Text(
              l10n.orderSnapshotFrozen(formatDayMonth(order.createdAt)),
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppSpaceTokens.s4),
            const AccuracyDisclaimer(),
          ],
        ],
      ),
    );
  }
}

/// Role-scoped actions per lifecycle state (order-lifecycle.md §2).
/// Danger ladder (CLASS 5): the rows here are quiet(-danger) rungs;
/// every irreversible transition passes an ARMED sheet first — and every
/// transition runs inside `runAction`, so a race/double-tap surfaces as
/// the failure toast instead of a silent StateError (D39).
class _Actions extends StatelessWidget {
  const _Actions({required this.order, required this.viewModel});

  final Order order;
  final OrderDetailViewModel viewModel;

  Future<void> _dispute(BuildContext context) async {
    final result = await showDisputeSheet(context);
    if (result != null && context.mounted) {
      await runAction(
        context,
        () => viewModel.openDispute(result.$1, detail: result.$2),
      );
    }
  }

  /// The shopper's one-tap refund 14 days past the due date: asked first,
  /// then sent as an overdue dispute that support reviews.
  Future<void> _requestRefund(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showOrderConfirmSheet(
      context,
      title: l10n.requestRefundTitle,
      body: l10n.requestRefundBody(order.designer.username),
      confirmLabel: l10n.requestRefundButton,
    );
    if ((confirmed ?? false) && context.mounted) {
      await runAction(
        context,
        () => viewModel.openDispute(DisputeReason.overdue),
      );
    }
  }

  Future<void> _decline(BuildContext context) async {
    final result = await showDeclineSheet(context);
    if (result != null && context.mounted) {
      // D04: the optional note rides the repository call.
      await runAction(
        context,
        () => viewModel.decline(result.$1, note: result.$2),
      );
    }
  }

  Future<void> _quote(BuildContext context) async {
    final result = await showQuoteSheet(
      context,
      suggestedCents: order.budgetCents,
      currency: order.currency,
    );
    if (result != null && context.mounted) {
      await runAction(
        context,
        () => viewModel.sendQuote(result.$1, dueAt: result.$2),
      );
    }
  }

  /// D08: confirming delivery releases the payout irreversibly — the
  /// armed sheet spells that out before anything moves (web ConfirmSheet
  /// copy).
  Future<void> _confirmDelivery(BuildContext context) async {
    final l10n = context.l10n;
    final confirmed = await showOrderConfirmSheet(
      context,
      title: l10n.confirmDeliveryTitle,
      body: l10n.confirmDeliveryBody(order.designer.username),
      confirmLabel: l10n.ordersConfirmDelivery,
    );
    if ((confirmed ?? false) && context.mounted) {
      await runAction(context, viewModel.confirmDelivery);
    }
  }

  /// D09: withdraw (requested) / reject quote (quoted) — one-tap cancel
  /// becomes a destructive armed sheet, with the quoted state named for
  /// what it is (web "Reject quote" parity).
  Future<void> _withdraw(BuildContext context) async {
    final l10n = context.l10n;
    final quoted = order.status == OrderStatus.quoted;
    final confirmed = await showOrderConfirmSheet(
      context,
      title: quoted ? l10n.rejectQuoteSheetTitle : l10n.withdrawSheetTitle,
      body: quoted ? l10n.rejectQuoteSheetBody : l10n.withdrawSheetBody,
      confirmLabel: quoted ? l10n.orderRejectQuote : l10n.orderWithdraw,
      destructive: true,
    );
    if ((confirmed ?? false) && context.mounted) {
      await runAction(context, viewModel.withdraw);
    }
  }

  /// D10: mark shipped through the ship sheet — tracking is optional but
  /// finally ENTERABLE (web ShipSheet parity).
  Future<void> _ship(BuildContext context) async {
    final result = await showShipSheet(
      context,
      labelAuto: order.shipping?.selected != null,
    );
    if (result != null && context.mounted) {
      await runAction(context, () => viewModel.ship(tracking: result.tracking));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final customer = order.viewerRole == OrderRole.customer;
    final children = <Widget>[];

    if (customer) {
      if (order.refundOpen) {
        children.add(
          Button(
            label: l10n.requestRefundButton,
            expand: true,
            onPressed: () => unawaited(_requestRefund(context)),
          ),
        );
      }
      if (order.status == OrderStatus.shipped) {
        children.add(
          Button(
            label: l10n.ordersConfirmDelivery,
            expand: true,
            onPressed: () => unawaited(_confirmDelivery(context)),
          ),
        );
      }
      if (order.status == OrderStatus.requested ||
          order.status == OrderStatus.quoted) {
        // Row-level rung of the danger ladder: quiet-danger, never a
        // bare destructive fill outside an armed sheet.
        children.add(
          Button(
            label: order.status == OrderStatus.quoted
                ? l10n.orderRejectQuote
                : l10n.orderWithdraw,
            kind: ButtonKind.quietDanger,
            expand: true,
            onPressed: () => unawaited(_withdraw(context)),
          ),
        );
      }
    } else {
      if (order.status == OrderStatus.requested) {
        children
          ..add(
            Button(
              label: l10n.ordersSendQuote,
              expand: true,
              onPressed: () => unawaited(_quote(context)),
            ),
          )
          ..add(
            Button(
              label: l10n.declineSubmit,
              kind: ButtonKind.quietDanger,
              expand: true,
              onPressed: () => unawaited(_decline(context)),
            ),
          );
      }
      if (order.status == OrderStatus.paid) {
        children.add(
          Button(
            label: l10n.orderStartWork,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: () =>
                unawaited(runAction(context, viewModel.startProgress)),
          ),
        );
      }
      if (order.status == OrderStatus.inProgress) {
        children.add(
          Button(
            label: l10n.orderMarkShipped,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: () => unawaited(_ship(context)),
          ),
        );
      }
    }

    // Dispute entry — either party, inside the dispute window
    // (order-lifecycle.md §1: paid/in_progress/shipped).
    final disputable = switch (order.status) {
      OrderStatus.paid || OrderStatus.inProgress || OrderStatus.shipped => true,
      _ => false,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final child in children)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
            child: child,
          ),
        if (disputable)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Button(
              label: l10n.orderSomethingWrong,
              kind: ButtonKind.ghost,
              size: ButtonSize.sm,
              onPressed: () => unawaited(_dispute(context)),
            ),
          ),
      ],
    );
  }
}

/// MI-17 thread bubble: own messages right on the accent fill, the
/// counterparty left on the surface. Carries the MI-18 send ladder (D40):
/// `sending` dims the bubble, `failed` swaps the timestamp for the retry
/// affordance so the text is never silently lost.
class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.entry, this.onRetry});

  final ThreadEntry entry;

  /// Non-null only for failed rows: tapping re-sends the same body.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final message = entry.message;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final own = message.own;

    final meta = switch (entry.sendState) {
      ThreadSendState.sending => Text(
        l10n.threadSending,
        style: typography.caption.copyWith(color: colors.textSecondary),
      ),
      ThreadSendState.failed => AppPressable(
        onPressed: onRetry,
        builder: (context, state) => Text(
          l10n.threadFailedRetry,
          style: typography.caption.copyWith(
            fontWeight: FontWeight.w600,
            color: colors.stateDanger,
            decoration: state.hovered || state.pressed
                ? TextDecoration.underline
                : null,
          ),
        ),
      ),
      ThreadSendState.sent => Text(
        formatClock(message.createdAt),
        style: typography.caption.copyWith(color: colors.textSecondary),
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
      child: Column(
        crossAxisAlignment: own
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: <Widget>[
          Opacity(
            // MI-18: the optimistic bubble reads in-flight until the
            // server echo lands.
            opacity: entry.sendState == ThreadSendState.sending ? 0.6 : 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s12,
                  vertical: AppSpaceTokens.s8,
                ),
                decoration: BoxDecoration(
                  color: own ? colors.accentDefault : colors.bgSurface,
                  border: own ? null : Border.all(color: colors.lineHairline),
                  borderRadius: BorderRadius.circular(radii.lg),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (message.imageUrls.isNotEmpty) ...<Widget>[
                      _ThreadPhotos(urls: message.imageUrls),
                      if (message.body.isNotEmpty)
                        const SizedBox(height: AppSpaceTokens.s8),
                    ],
                    if (message.body.isNotEmpty)
                      Text(
                        message.body,
                        style: typography.body.copyWith(
                          color: own ? colors.textOnAccent : colors.textPrimary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s2),
          meta,
        ],
      ),
    );
  }
}

/// A message's pictures inside its bubble: one wide, several in a
/// two-column grid of up to four with a +N on the last.
class _ThreadPhotos extends StatelessWidget {
  const _ThreadPhotos({required this.urls});

  final List<String> urls;

  static const double _width = 200;
  static const double _gap = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    if (urls.length == 1) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(radii.md),
        child: Image(
          key: const ValueKey<String>('order-thread-photo-0'),
          image: seedMediaImage(urls.first),
          width: _width,
          height: 150,
          fit: BoxFit.cover,
        ),
      );
    }
    final shown = urls.take(_maxThreadPhotosShown).toList();
    final extra = urls.length - shown.length;
    const tile = (_width - _gap) / 2;
    Widget cell(int i) => ClipRRect(
      borderRadius: BorderRadius.circular(radii.md),
      child: Stack(
        children: <Widget>[
          Image(
            key: ValueKey<String>('order-thread-photo-$i'),
            image: seedMediaImage(shown[i]),
            width: tile,
            height: tile,
            fit: BoxFit.cover,
          ),
          if (extra > 0 && i == shown.length - 1)
            Positioned.fill(
              child: ColoredBox(
                color: colors.textPrimary.withValues(alpha: 0.5),
                child: Center(
                  child: Text(
                    '+$extra',
                    style: typography.heading.copyWith(
                      color: colors.bgSurface,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return SizedBox(
      width: _width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: _gap,
        children: <Widget>[
          for (var r = 0; r < shown.length; r += 2)
            Row(
              spacing: _gap,
              children: <Widget>[
                cell(r),
                if (r + 1 < shown.length) cell(r + 1),
              ],
            ),
        ],
      ),
    );
  }
}

/// How many photos one message carries (the API's limit) and how many its
/// bubble draws.
const int _maxThreadPhotos = 10;
const int _maxThreadPhotosShown = 4;

class _Composer extends ConsumerStatefulWidget {
  const _Composer({required this.order, required this.viewModel});

  final Order order;
  final OrderDetailViewModel viewModel;

  @override
  ConsumerState<_Composer> createState() => _ComposerState();
}

class _ComposerState extends ConsumerState<_Composer> {
  final TextEditingController _controller = TextEditingController();

  /// The photos waiting to go with the next message.
  final List<String> _staged = <String>[];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _controller.text;
    final photos = List<String>.of(_staged);
    if (body.trim().isEmpty && photos.isEmpty) return;
    // MI-18 (D40): the optimistic bubble takes custody of the text in
    // the same frame (web parity: the composer clears at send; a failed
    // send keeps the text alive in the failed bubble with retry, so
    // nothing is ever silently lost).
    _controller.clear();
    setState(_staged.clear);
    await widget.viewModel.sendMessage(body, photoPaths: photos);
  }

  Future<void> _pickPhotos() async {
    final room = _maxThreadPhotos - _staged.length;
    if (room <= 0) {
      showAppToast(
        context,
        context.l10n.chatPhotosLimit,
        kind: ToastKind.error,
      );
      return;
    }
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: room);
    if (!mounted || picked.isEmpty) return;
    if (picked.length > room) {
      showAppToast(
        context,
        context.l10n.chatPhotosLimit,
        kind: ToastKind.error,
      );
    }
    setState(() => _staged.addAll(picked.take(room).map((p) => p.url)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;
    final radii = Theme.of(context).extension<AppRadii>()!;
    final counterparty = widget.order.viewerRole == OrderRole.customer
        ? widget.order.designer.username
        : widget.order.customer.username;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgGround,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpaceTokens.s20,
            AppSpaceTokens.s8,
            AppSpaceTokens.s12,
            AppSpaceTokens.s8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (_staged.isNotEmpty)
                SizedBox(
                  height: 72,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    padding: const EdgeInsets.only(
                      top: AppSpaceTokens.s8,
                      bottom: AppSpaceTokens.s4,
                    ),
                    itemCount: _staged.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: AppSpaceTokens.s8),
                    itemBuilder: (context, i) => Stack(
                      clipBehavior: Clip.none,
                      children: <Widget>[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(radii.md),
                          child: Image(
                            key: ValueKey<String>('order-staged-photo-$i'),
                            image: seedMediaImage(_staged[i]),
                            width: 60,
                            height: 60,
                            fit: BoxFit.cover,
                          ),
                        ),
                        PositionedDirectional(
                          top: 0,
                          end: 0,
                          child: AppIconButton(
                            icon: LucideIcons.x,
                            size: AppIconButtonSize.s,
                            semanticLabel: l10n.chatPhotoRemove,
                            onPressed: () =>
                                setState(() => _staged.removeAt(i)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  AppIconButton(
                    icon: LucideIcons.image,
                    style: AppIconButtonStyle.bare,
                    semanticLabel: l10n.chatAttachLibrary,
                    onPressed: () => unawaited(_pickPhotos()),
                  ),
                  Expanded(
                    child: AppTextField(
                      controller: _controller,
                      hintText: l10n.orderThreadHint(counterparty),
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => unawaited(_send()),
                    ),
                  ),
                  AppIconButton(
                    icon: LucideIcons.send,
                    semanticLabel: l10n.orderThreadSendLabel,
                    onPressed: () => unawaited(_send()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
