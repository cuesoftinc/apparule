import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:apparule/src/core/ui/timeline_connector.dart';
import 'package:apparule/src/core/ui/trailing_cap.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/order_action_sheets.dart';
import 'package:apparule/src/features/orders/presentation/order_clock_copy.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_view_model.dart';
import 'package:apparule/src/features/orders/presentation/order_settlement_copy.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/features/reviews/presentation/order_review_section.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Page { order, details, dispute }

/// An order on a medium or expanded window: the summary card, the state
/// notice, the progress timeline and the actions that follow the content.
/// The measurement, delivery and notes page and the dispute form open in
/// place of it, and Back returns.
class OrderDetailPad extends ConsumerStatefulWidget {
  const OrderDetailPad({required this.orderId, this.inPane = false, super.key});

  final String orderId;

  /// Beside the Orders list: the list's Back is the way out, so the order
  /// draws none of its own (its details and dispute pages keep theirs).
  final bool inPane;

  @override
  ConsumerState<OrderDetailPad> createState() => _OrderDetailPadState();
}

class _OrderDetailPadState extends ConsumerState<OrderDetailPad> {
  _Page _page = _Page.order;

  void _leave() {
    if (context.canPop()) {
      context.pop();
    } else {
      const OrdersRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(orderDetailViewModelProvider(widget.orderId));
    final listed = ref
        .watch(ordersViewModelProvider)
        .value
        ?.items
        .where((order) => order.id == widget.orderId)
        .firstOrNull;
    final number = state.value?.order.orderNumber ?? listed?.orderNumber;
    final title = number == null
        ? l10n.padOrderTitlePlain
        : l10n.padOrderTitle(number);

    if (_page == _Page.dispute && state.value != null) {
      return OrderDisputePad(
        orderId: widget.orderId,
        onBack: () => setState(() => _page = _Page.order),
        onDone: () => setState(() => _page = _Page.order),
      );
    }
    if (_page == _Page.details && state.value != null) {
      return PadPage(
        title: title,
        onBack: () => setState(() => _page = _Page.order),
        body: _OrderColumns(
          look: ({required fill}) =>
              PadOrderLook(order: state.value!.order, fill: fill),
          story: _Details(order: state.value!.order),
        ),
      );
    }

    return PadPage(
      title: title,
      onBack: widget.inPane ? null : _leave,
      body: switch (state) {
        AsyncData(:final value) => _OrderPage(
          state: value,
          onDetails: () => setState(() => _page = _Page.details),
          onDispute: () => setState(() => _page = _Page.dispute),
        ),
        AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
          EmptyStateBody(
            kind: isNotFound(error)
                ? EmptyStateKind.orderNotFound
                : EmptyStateKind.orderUnavailable,
            onCta: () => const OrdersRoute().go(context),
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
          ),
        AsyncError() => Center(
          child: Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
              title: l10n.screenLoadFailed,
              actionLabel: l10n.padTryAgain,
              onAction: () =>
                  ref.invalidate(orderDetailViewModelProvider(widget.orderId)),
            ),
          ),
        ),
        _ => const PadOrderDetailSkeleton(),
      },
    );
  }
}

/// The narrowest an order page sets its look beside its progress; a
/// narrower page stacks them.
const double kOrderColumnsMin = 480;

/// The narrowest the state, progress and actions column gets beside a
/// full-height look.
const double kOrderStoryMin = 280;

/// The least width of a full-height look, as a share of the page's
/// height, so the look still reads from side to side (a 4:5 look then
/// shows about 40% of its width).
const double kOrderLookShare = 0.28;

/// How an order page sets its look: [aside] (the 4:5 look beside the
/// story, a landscape page), [full] (the look the page's full height beside
/// the story, a portrait page) or [above] (the 4:5 look across a portrait
/// pane too narrow for both, the story under it).
enum OrderLookFit { aside, full, above }

/// The layout of an order page whose body is [box]: how the look sits, its
/// width and the gap to the story.
({OrderLookFit fit, double look, double gap}) orderColumns(BoxConstraints box) {
  final inner = box.maxWidth - 2 * kPadInset;
  final gap = inner >= 640 ? AppSpaceTokens.s40 : AppSpaceTokens.s24;
  final aside = (inner * 0.4).clamp(200.0, 400.0).roundToDouble();
  if (inner < kOrderColumnsMin) {
    return (fit: OrderLookFit.above, look: inner, gap: gap);
  }
  // A page taller than wide fills its height: the look runs from the top
  // to the bottom of the page beside the story (C84), or across the page
  // above it where the story would get too little room.
  if (!box.hasBoundedHeight || box.maxHeight <= box.maxWidth) {
    return (fit: OrderLookFit.aside, look: aside, gap: gap);
  }
  final need = (kOrderLookShare * box.maxHeight).roundToDouble();
  final half = ((inner - gap) / 2).roundToDouble();
  final look = need > half ? need : half;
  if (inner - gap - look < kOrderStoryMin) {
    return (fit: OrderLookFit.above, look: inner, gap: gap);
  }
  return (fit: OrderLookFit.full, look: look, gap: gap);
}

/// An order page's body: the look and the [story] beside it, then [below]
/// (across the page beside a 4:5 look, under the story beside a
/// full-height one); a pane too narrow for both stacks them. It scrolls as
/// one. [look] builds the look to fill its box (`fill`) or at 4:5.
class _OrderColumns extends StatelessWidget {
  const _OrderColumns({
    required this.look,
    required this.story,
    this.below,
    this.physics,
  });

  final Widget Function({required bool fill}) look;
  final Widget story;

  /// After the story: under it beside a full-height look, else across the
  /// page.
  final Widget? below;
  final ScrollPhysics? physics;

  static const EdgeInsets _padding = EdgeInsets.fromLTRB(
    kPadInset,
    AppLayoutTokens.blockGap,
    kPadInset,
    AppSpaceTokens.s32,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = orderColumns(box);
        final children = switch (columns.fit) {
          OrderLookFit.full => <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: columns.look,
                  height: box.maxHeight - _padding.vertical,
                  child: look(fill: true),
                ),
                SizedBox(width: columns.gap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppLayoutTokens.sectionGap,
                    children: <Widget>[story, ?below],
                  ),
                ),
              ],
            ),
          ],
          OrderLookFit.aside => <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(width: columns.look, child: look(fill: false)),
                SizedBox(width: columns.gap),
                Expanded(child: story),
              ],
            ),
            ?below,
          ],
          OrderLookFit.above => <Widget>[look(fill: false), story, ?below],
        };
        return SingleChildScrollView(
          physics: physics,
          padding: _padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppLayoutTokens.sectionGap,
            children: children,
          ),
        );
      },
    );
  }
}

/// The loading state in the loaded layout: the look's picture and lines
/// beside (or over) the notice, the progress steps and a button, as bones
/// (also the order pane beside a loading Orders list).
class PadOrderDetailSkeleton extends StatelessWidget {
  const PadOrderDetailSkeleton({super.key});

  static const Widget _step = Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: AppSpaceTokens.s16,
    children: <Widget>[
      Skeleton.block(width: 12, height: 12, round: true),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Skeleton.block(width: 160, height: 14),
          Skeleton.block(width: 110, height: 12),
        ],
      ),
    ],
  );

  static const Widget _detailRow = Row(
    spacing: AppSpaceTokens.s16,
    children: <Widget>[
      Skeleton.block(width: 24, height: 24, radius: 6),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Skeleton.block(width: 180, height: 14),
          Skeleton.block(width: 120, height: 12),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final radii = context.appRadii;
    const lines = <Widget>[
      SizedBox(height: AppSpaceTokens.s4),
      Skeleton.block(width: 180, height: 14),
      Skeleton.block(width: 120, height: 12),
      Skeleton.block(width: 80, height: 14),
    ];
    return _OrderColumns(
      physics: const NeverScrollableScrollPhysics(),
      // The measurements and delivery cards under the story.
      below: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          AppSurface(
            padding: EdgeInsets.all(AppLayoutTokens.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s24,
              children: <Widget>[
                Skeleton.block(width: 140, height: 14),
                _detailRow,
                _detailRow,
                _detailRow,
                _detailRow,
              ],
            ),
          ),
        ],
      ),
      look: ({required fill}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          if (fill)
            Expanded(
              child: Skeleton.block(
                width: double.infinity,
                height: double.infinity,
                radius: radii.md,
              ),
            )
          else
            const AspectRatio(
              aspectRatio: 4 / 5,
              child: Skeleton.block(
                width: double.infinity,
                height: double.infinity,
              ),
            ),
          ...lines,
        ],
      ),
      story: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          const Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              Skeleton.block(width: 24, height: 24, radius: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 200, height: 14),
                    Skeleton.block(width: double.infinity, height: 12),
                    Skeleton.block(width: 260, height: 12),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          const Skeleton.block(width: 100, height: 14),
          for (var i = 0; i < 6; i++) _step,
          Skeleton.block(
            width: double.infinity,
            height: 48,
            radius: radii.pill,
          ),
          const Center(child: Skeleton.block(width: 160, height: 12)),
        ],
      ),
    );
  }
}

class _OrderPage extends ConsumerWidget {
  const _OrderPage({
    required this.state,
    required this.onDetails,
    required this.onDispute,
  });

  final OrderDetailState state;
  final VoidCallback onDetails;
  final VoidCallback onDispute;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = state.order;
    final l10n = context.l10n;
    final colors = context.appColors;
    return _OrderColumns(
      // The measurements, delivery and notes follow across the page, so a
      // tall window shows the whole order (C84); the look still opens them
      // as their own page.
      below: _Details(order: order),
      look: ({required fill}) =>
          PadOrderLook(order: order, fill: fill, onPressed: onDetails),
      story: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Notice(order: order),
          if (settlementNotice(l10n, order) case final notice?) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            PadNotice(
              icon: AppIcons.alertCircle,
              tone: notice.alert ? colors.stateTight : null,
              title: notice.title,
              body: notice.body,
            ),
          ],
          const SizedBox(height: AppLayoutTokens.sectionGap),
          Text(
            l10n.padProgress,
            style: context.appType.bodyStrong.copyWith(
              color: context.appColors.textPrimary,
            ),
          ),
          const SizedBox(height: AppLayoutTokens.blockGap),
          _Timeline(order: order),
          const SizedBox(height: AppLayoutTokens.sectionGap),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: kPadButtonMax),
              child: _Actions(
                order: order,
                paying: state.paying,
                onDispute: onDispute,
                viewModel: ref.read(
                  orderDetailViewModelProvider(order.id).notifier,
                ),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: kPadButtonMax),
              child: OrderReviewSection(order: order),
            ),
          ),
        ],
      ),
    );
  }
}

/// The order's look as the page's picture: the photo at 4:5 (or, with
/// [fill], filling the card's height from head to hem), then its title,
/// who it is with, the price and the state badge. Tapping it opens the
/// measurements, delivery and notes.
class PadOrderLook extends StatelessWidget {
  const PadOrderLook({
    required this.order,
    this.fill = false,
    this.onPressed,
    super.key,
  });

  final Order order;

  /// The card fills a bounded height: the photo takes what the lines under
  /// it leave.
  final bool fill;
  final VoidCallback? onPressed;

  /// The picture's box, for layout tests.
  @visibleForTesting
  static const Key mediaKey = ValueKey<String>('order-look-media');

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final counterparty = order.viewerRole == OrderRole.customer
        ? l10n.ordersDesignerLine(order.designer.username)
        : l10n.ordersCustomerLine(order.customer.username);
    final amount = order.displayAmountCents;
    final photo = ColoredBox(
      color: colors.bgRaised,
      child: Image(
        image: seedMediaImage(order.post.thumbUrl),
        fit: fill ? BoxFit.contain : BoxFit.cover,
        semanticLabel: order.post.caption,
      ),
    );
    final picture = ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(context.appRadii.lg),
      ),
      child: fill
          ? SizedBox(key: mediaKey, width: double.infinity, child: photo)
          : AspectRatio(key: mediaKey, aspectRatio: 4 / 5, child: photo),
    );
    return PadCard(
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      semanticLabel: '${order.orderNumber} ${order.post.caption}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (fill) Expanded(child: picture) else picture,
          Padding(
            padding: const EdgeInsets.all(AppLayoutTokens.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  order.post.caption,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: AppSpaceTokens.s4),
                Text(
                  counterparty,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: AppSpaceTokens.s8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        amount == null
                            ? ''
                            : formatMoney(amount, currency: order.currency),
                        maxLines: 1,
                        style: type.price.copyWith(
                          color: colors.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    AppTrailingCap(
                      child: AppBadge(
                        label: statusPillOf(order.status).label(context.l10n),
                        kind: _badgeOf(order.status),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

AppBadgeKind _badgeOf(OrderStatus status) => padBadgeOf(status);

/// The order's look, title, who it is with, price and state badge.
class PadOrderSummary extends StatelessWidget {
  const PadOrderSummary({required this.order, this.onPressed, super.key});

  final Order order;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final counterparty = order.viewerRole == OrderRole.customer
        ? l10n.ordersDesignerLine(order.designer.username)
        : l10n.ordersCustomerLine(order.customer.username);
    final amount = order.displayAmountCents;
    return PadCard(
      onPressed: onPressed,
      semanticLabel: '${order.orderNumber} ${order.post.caption}',
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(context.appRadii.md),
            child: Image(
              image: seedMediaImage(order.post.thumbUrl),
              width: 64,
              height: 64,
              fit: BoxFit.cover,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  order.post.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodyStrong.copyWith(color: colors.textPrimary),
                ),
                Text(
                  counterparty,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
                const SizedBox(height: AppSpaceTokens.s4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        amount == null
                            ? ''
                            : formatMoney(amount, currency: order.currency),
                        maxLines: 1,
                        style: type.price.copyWith(
                          color: colors.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                    AppTrailingCap(
                      child: AppBadge(
                        label: statusPillOf(order.status).label(context.l10n),
                        kind: _badgeOf(order.status),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The title and line under the summary: what the state means for this side.
class _Notice extends StatelessWidget {
  const _Notice({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final customer = order.viewerRole == OrderRole.customer;
    final name = customer ? order.designer.username : order.customer.username;
    final (
      IconData icon,
      Color? tone,
      String title,
      String body,
    ) = switch (order.status) {
      OrderStatus.paid ||
      OrderStatus.inProgress when refundNotice(l10n, order) != null => (
        AppIcons.alertCircle,
        colors.stateTight,
        refundNotice(l10n, order)!.title,
        refundNotice(l10n, order)!.body,
      ),
      OrderStatus.requested =>
        customer
            ? (
                AppIcons.bell,
                null,
                l10n.padNoticeRequestedTitle,
                l10n.padNoticeRequestedBody(name),
              )
            : (
                AppIcons.bell,
                null,
                l10n.padNoticeDRequestedTitle,
                l10n.padNoticeDRequestedBody,
              ),
      OrderStatus.quoted =>
        customer
            ? (
                AppIcons.bell,
                null,
                l10n.padNoticeQuotedTitle,
                l10n.padNoticeQuotedBody,
              )
            : (
                AppIcons.bell,
                null,
                l10n.padNoticeDQuotedTitle,
                l10n.padNoticeDQuotedBody,
              ),
      OrderStatus.declined => (
        AppIcons.alertCircle,
        colors.stateTight,
        l10n.padNoticeDeclinedTitle,
        customer
            ? l10n.padNoticeDeclinedBody(name)
            : l10n.padNoticeDDeclinedBody,
      ),
      OrderStatus.paid =>
        customer
            ? (
                AppIcons.check,
                colors.stateFits,
                l10n.padNoticePaidTitle,
                l10n.padNoticePaidBody(name),
              )
            : (
                AppIcons.check,
                colors.stateFits,
                l10n.padNoticeDPaidTitle,
                l10n.padNoticeDPaidBody,
              ),
      OrderStatus.inProgress =>
        customer
            ? (
                AppIcons.bell,
                null,
                l10n.padNoticeInProgressTitle,
                l10n.padNoticeInProgressBody(name),
              )
            : (
                AppIcons.bell,
                null,
                l10n.padNoticeDInProgressTitle,
                l10n.padNoticeDInProgressBody,
              ),
      OrderStatus.shipped => (
        AppIcons.bell,
        null,
        l10n.padNoticeShippedTitle,
        customer
            ? l10n.padNoticeShippedBody(releaseWhen(l10n, order))
            : l10n.padNoticeDShippedBody(releaseWhen(l10n, order)),
      ),
      OrderStatus.delivered => (
        AppIcons.check,
        colors.stateFits,
        l10n.padNoticeDeliveredTitle,
        customer ? l10n.padNoticeDeliveredBody : l10n.padNoticeDDeliveredBody,
      ),
      OrderStatus.disputed => (
        AppIcons.alertCircle,
        colors.stateTight,
        l10n.padNoticeDisputedTitle,
        l10n.padNoticeDisputedBody,
      ),
      OrderStatus.refunded => (
        AppIcons.check,
        colors.stateFits,
        l10n.padNoticeRefundedTitle,
        l10n.padNoticeRefundedBody,
      ),
      OrderStatus.cancelled => (
        AppIcons.bell,
        null,
        l10n.padNoticeCancelledTitle,
        l10n.padNoticeCancelledBody,
      ),
    };
    return PadNotice(icon: icon, tone: tone, title: title, body: body);
  }
}

/// The progress timeline: every event so far and the steps still to come.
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

  static const Set<String> _errorKinds = <String>{
    'declined',
    'disputed',
    'refunded',
    'cancelled',
  };

  static const Set<OrderStatus> _settled = <OrderStatus>{
    OrderStatus.delivered,
    OrderStatus.refunded,
    OrderStatus.declined,
    OrderStatus.cancelled,
  };

  TimelineDotState _dotOf(OrderEvent event, {required bool last}) {
    if (!last) return TimelineDotState.done;
    if (_errorKinds.contains(event.kind) &&
        order.status != OrderStatus.disputed) {
      return TimelineDotState.current;
    }
    return _settled.contains(order.status)
        ? TimelineDotState.done
        : TimelineDotState.current;
  }

  String _label(BuildContext context, String kind) {
    final l10n = context.l10n;
    return switch (kind) {
      'requested' => l10n.timelineRequested,
      'quoted' => l10n.padTimelineQuoted,
      'paid' => l10n.padTimelinePaid,
      'in_progress' => l10n.padTimelineInProgress,
      'shipped' => l10n.timelineShipped,
      'delivered' => l10n.timelineDelivered,
      'disputed' => l10n.padTimelineDisputed,
      'declined' => l10n.timelineDeclined,
      'refunded' => l10n.timelineRefunded,
      'cancelled' => l10n.timelineCancelled,
      final other => clockEventLabel(l10n, other) ?? other,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final index = _happyPath.indexOf(order.status);
    final pending = index < 0
        ? const <OrderStatus>[]
        : _happyPath.sublist(index + 1);

    Widget row({
      required TimelineDotState dot,
      required String label,
      required String meta,
      required bool last,
      bool strong = false,
      bool dim = false,
    }) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TimelineConnector(state: dot, last: last),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: last ? 0 : AppLayoutTokens.blockGap,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: (strong ? type.bodyStrong : type.body).copyWith(
                        color: dim ? colors.textSecondary : colors.textPrimary,
                      ),
                    ),
                    Text(
                      meta,
                      style: type.caption.copyWith(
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

    final events = order.events;
    return Column(
      children: <Widget>[
        for (final (i, event) in events.indexed)
          row(
            dot: _dotOf(event, last: i == events.length - 1),
            label: _label(context, event.kind),
            meta: formatDateClock(event.createdAt),
            strong: i == events.length - 1,
            last: i == events.length - 1 && pending.isEmpty,
          ),
        for (final (i, status) in pending.indexed)
          row(
            dot: TimelineDotState.upcoming,
            label: _label(context, status.wireName),
            meta: l10n.timelinePending,
            last: i == pending.length - 1,
            dim: true,
          ),
      ],
    );
  }
}

/// The actions each state offers this side, under the timeline.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.order,
    required this.paying,
    required this.onDispute,
    required this.viewModel,
  });

  final Order order;
  final bool paying;
  final VoidCallback onDispute;
  final OrderDetailViewModel viewModel;

  Future<void> _message(BuildContext context) =>
      OrderThreadRoute(orderId: order.id).push<void>(context);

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

  Future<void> _decline(BuildContext context) async {
    final result = await showDeclineSheet(context);
    if (result != null && context.mounted) {
      await runAction(
        context,
        () => viewModel.decline(result.$1, note: result.$2),
      );
    }
  }

  Future<void> _ship(BuildContext context) async {
    final result = await showShipSheet(context);
    if (result != null && context.mounted) {
      await runAction(context, () => viewModel.ship(tracking: result.tracking));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final customer = order.viewerRole == OrderRole.customer;
    final amount = order.quoteCents == null
        ? ''
        : formatMoney(order.quoteCents!, currency: order.currency);

    Button action(
      String label,
      VoidCallback onPressed, {
      ButtonKind kind = ButtonKind.secondary,
      bool loading = false,
    }) => Button(
      label: label,
      kind: kind,
      expand: true,
      loading: loading,
      onPressed: onPressed,
    );

    final buttons = <Button>[];
    if (customer) {
      switch (order.status) {
        case OrderStatus.requested:
          buttons.add(
            action(l10n.padCancelRequest, () => unawaited(_withdraw(context))),
          );
        case OrderStatus.quoted:
          buttons
            ..add(
              action(
                l10n.ordersPayCta(amount),
                () => unawaited(
                  runAction(
                    context,
                    viewModel.pay,
                    failureText: l10n.payFailedToast,
                  ),
                ),
                kind: ButtonKind.primary,
                loading: paying,
              ),
            )
            ..add(
              action(l10n.padDeclineQuote, () => unawaited(_withdraw(context))),
            );
        case OrderStatus.declined:
          // The post is gone when the designer deleted it: nothing to request.
          if (order.post.id.isNotEmpty) {
            buttons.add(
              action(
                l10n.padRequestAnother,
                () => unawaited(
                  RequestRoute(postId: order.post.id).push<void>(context),
                ),
                kind: ButtonKind.primary,
              ),
            );
          }
        case OrderStatus.shipped:
          buttons
            ..add(
              action(
                l10n.ordersConfirmDelivery,
                () => unawaited(_confirmDelivery(context)),
                kind: ButtonKind.primary,
              ),
            )
            ..add(
              action(
                l10n.padMessageDesigner,
                () => unawaited(_message(context)),
              ),
            );
        case OrderStatus.disputed:
          buttons.add(
            action(l10n.padMessageSupport, () => unawaited(_message(context))),
          );
        case OrderStatus.paid ||
            OrderStatus.inProgress ||
            OrderStatus.delivered:
          if (order.refundOpen) {
            buttons.add(
              action(
                l10n.requestRefundButton,
                () => unawaited(_requestRefund(context)),
                kind: ButtonKind.primary,
              ),
            );
          }
          buttons.add(
            action(l10n.padMessageDesigner, () => unawaited(_message(context))),
          );
        case OrderStatus.refunded || OrderStatus.cancelled:
          break;
      }
    } else {
      switch (order.status) {
        case OrderStatus.requested:
          buttons
            ..add(
              action(
                l10n.ordersSendQuote,
                () => unawaited(_quote(context)),
                kind: ButtonKind.primary,
              ),
            )
            ..add(
              action(
                l10n.declineSubmit,
                () => unawaited(_decline(context)),
                kind: ButtonKind.quietDanger,
              ),
            );
        case OrderStatus.paid:
          buttons
            ..add(
              action(
                l10n.orderStartWork,
                () => unawaited(runAction(context, viewModel.startProgress)),
                kind: ButtonKind.primary,
              ),
            )
            ..add(
              action(
                l10n.padMessageCustomer,
                () => unawaited(_message(context)),
              ),
            );
        case OrderStatus.inProgress:
          buttons
            ..add(
              action(
                l10n.orderMarkShipped,
                () => unawaited(_ship(context)),
                kind: ButtonKind.primary,
              ),
            )
            ..add(
              action(
                l10n.padMessageCustomer,
                () => unawaited(_message(context)),
              ),
            );
        case OrderStatus.quoted || OrderStatus.shipped || OrderStatus.delivered:
          buttons.add(
            action(l10n.padMessageCustomer, () => unawaited(_message(context))),
          );
        case OrderStatus.disputed:
          buttons.add(
            action(l10n.padMessageSupport, () => unawaited(_message(context))),
          );
        case OrderStatus.declined ||
            OrderStatus.refunded ||
            OrderStatus.cancelled:
          break;
      }
    }

    final disputable = switch (order.status) {
      OrderStatus.paid || OrderStatus.inProgress || OrderStatus.shipped => true,
      _ => false,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        ...buttons,
        if (disputable)
          Align(
            child: ButtonTouchTarget(
              child: Button(
                label: l10n.orderSomethingWrong,
                kind: ButtonKind.ghost,
                onPressed: onDispute,
              ),
            ),
          ),
      ],
    );
  }
}

/// The measurement snapshot, delivery address and notes of an order.
class _Details extends StatelessWidget {
  const _Details({required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final delivery = order.delivery;

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
      child: Text(
        text,
        style: type.bodyStrong.copyWith(color: colors.textPrimary),
      ),
    );

    Widget row(IconData icon, String title, String detail) => Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
      child: Row(
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Icon(icon, size: AppIconTokens.md, color: colors.textPrimary),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: type.body.copyWith(color: colors.textPrimary),
                ),
                Text(
                  detail,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final snapshot = order.snapshot;
    final measuredOn = <String>[
      if (snapshot.measuredAt case final at?) formatMonthDayYear(at),
      if (snapshot.method.isNotEmpty)
        isManualMethod(snapshot.method)
            ? l10n.vaultSessionManual
            : l10n.vaultSessionScan,
    ].join(' · ');
    final measurements = <Widget>[
      if (snapshot.measurements.isEmpty)
        row(
          AppIcons.ruler,
          l10n.orderSnapshotEmpty,
          l10n.orderSnapshotEmptyDetail,
        )
      else ...<Widget>[
        row(
          AppIcons.ruler,
          l10n.requestSnapshotValues(snapshot.measurements.length),
          measuredOn,
        ),
        for (final measurement in snapshot.measurements)
          row(
            AppIcons.ruler,
            humanizeMeasureName(measurement.name, context.l10n),
            '${formatCm(measurement.valueCm)} · '
            '${formatCm(measurement.valueCm, MeasureUnit.cm)}',
          ),
      ],
    ];

    // Each part is a card across the page, so the details use the pane's
    // width (C84); a wide card sets its measurements in two columns.
    Widget card(String title, List<Widget> rows) => PadCard(
      padding: const EdgeInsets.fromLTRB(
        AppLayoutTokens.cardPadding,
        AppLayoutTokens.itemGap,
        AppLayoutTokens.cardPadding,
        AppLayoutTokens.itemGap,
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final columns = box.maxWidth >= kDetailsTwoColumnsMin ? 2 : 1;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              heading(title),
              for (var i = 0; i < rows.length; i += columns)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppLayoutTokens.blockGap,
                  children: <Widget>[
                    for (var j = i; j < i + columns; j++)
                      Expanded(
                        child: j < rows.length
                            ? rows[j]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayoutTokens.blockGap,
      children: <Widget>[
        card(l10n.padDetailsMeasurements, measurements),
        if (delivery != null)
          card(l10n.padDetailsDelivery, <Widget>[
            row(
              AppIcons.mapPin,
              delivery.recipientName,
              '${delivery.line1}, ${delivery.city}',
            ),
          ]),
        if (order.notes.isNotEmpty)
          card(l10n.padDetailsNotes, <Widget>[
            row(AppIcons.fileText, l10n.padDetailsNotes, order.notes),
          ]),
      ],
    );
  }
}

/// The narrowest a details card sets its rows in two columns.
const double kDetailsTwoColumnsMin = 480;

/// The Open a Dispute page: the reason, the details, the photos and the
/// submit that follows them.
class OrderDisputePad extends ConsumerStatefulWidget {
  const OrderDisputePad({
    required this.orderId,
    required this.onBack,
    required this.onDone,
    super.key,
  });

  final String orderId;
  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  ConsumerState<OrderDisputePad> createState() => _OrderDisputePadState();
}

class _OrderDisputePadState extends ConsumerState<OrderDisputePad> {
  DisputeReason? _reason;
  final TextEditingController _detail = TextEditingController();
  bool _failed = false;
  bool _sending = false;

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _failed = false;
    });
    try {
      await ref
          .read(orderDetailViewModelProvider(widget.orderId).notifier)
          .openDispute(
            reason,
            detail: _detail.text.trim().isEmpty ? null : _detail.text.trim(),
          );
      if (mounted) widget.onDone();
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final order = ref
        .watch(orderDetailViewModelProvider(widget.orderId))
        .value
        ?.order;
    final submit = Align(
      alignment: AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kPadButtonMax),
        child: Button(
          label: l10n.padDisputeSubmit,
          expand: true,
          loading: _sending,
          onPressed: _reason == null ? null : () => unawaited(_submit()),
        ),
      ),
    );
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_failed)
          PadNotice(
            icon: AppIcons.alertCircle,
            tone: colors.stateDanger,
            title: l10n.padDisputeFailedTitle,
            body: l10n.padDisputeFailedBody,
          ),
        PadSelectField(
          label: l10n.padDisputeReason,
          value: _reason == null ? null : disputeReasonLabel(context, _reason!),
          hintText: l10n.disputeReasonPlaceholder,
          onPressed: () async {
            final picked = await showAppSelectSheet<DisputeReason>(
              context,
              title: l10n.padDisputeReason,
              selected: _reason,
              options: <AppSelectOption<DisputeReason>>[
                for (final reason in DisputeReason.formValues)
                  AppSelectOption<DisputeReason>(
                    value: reason,
                    label: disputeReasonLabel(context, reason),
                  ),
              ],
            );
            if (picked != null) setState(() => _reason = picked);
          },
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        AppTextField(
          label: l10n.padDisputeDetails,
          controller: _detail,
          minLines: 1,
          maxLines: 4,
          maxLength: 500,
          hintText: l10n.disputeDetailHint,
          helperText: l10n.padDisputeHint,
        ),
        const SizedBox(height: AppLayoutTokens.blockGap),
        Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Icon(
              AppIcons.camera,
              size: AppIconTokens.md,
              color: colors.textSecondary,
            ),
            Text(
              l10n.padDisputeAddPhotos,
              style: type.body.copyWith(color: colors.textPrimary),
            ),
          ],
        ),
        const SizedBox(height: AppLayoutTokens.sectionGap),
        submit,
      ],
    );
    return PadPage(
      title: l10n.padDisputeTitle,
      onBack: widget.onBack,
      body: order == null
          ? PadScroll(top: AppLayoutTokens.blockGap, children: <Widget>[form])
          : _OrderColumns(
              look: ({required fill}) => PadOrderLook(order: order, fill: fill),
              story: form,
            ),
    );
  }
}
