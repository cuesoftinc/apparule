import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart'
    show statusPillOf;
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The Orders list's pane width beside an order: 380 of the 1006 beside the
/// rail on the Figma landscape frames, 300 at the least (portrait).
const double kOrdersListPane = 380;

/// The list pane's share of the room the panes get.
const double kOrdersListShare = 380 / 1006;

/// The narrowest an order page gets beside the list: an order's timeline,
/// actions and summary card need this much, so a narrower window shows the
/// list and the order one at a time across the region.
const double kOrderPaneMin = 400;

/// The narrowest an order card gets in the list's columns across the region.
const double kOrdersCardMin = 280;

/// Whether the window holds the Orders list beside an order: the list at
/// its widest beside an order of [kOrderPaneMin] (the 11 and 12.9 inch
/// portrait windows and every landscape one).
bool hasOrderPanes(BuildContext context) {
  if (context.windowClass.isCompact) return false;
  final leftInset = WindowInfo.maybeOf(context)?.leftInset ?? 0;
  return panesWidth(context.windowSize.width, leftInset: leftInset) >=
      kOrdersListPane + kOrderPaneMin;
}

/// The list filter the chips above the Orders list pick.
enum OrdersFilter {
  all,
  active,
  done;

  bool admits(OrderStatus status) => switch (this) {
    OrdersFilter.all => true,
    OrdersFilter.active => !_settled(status),
    OrdersFilter.done => _settled(status),
  };

  static bool _settled(OrderStatus status) => switch (status) {
    OrderStatus.delivered ||
    OrderStatus.refunded ||
    OrderStatus.declined ||
    OrderStatus.cancelled => true,
    _ => false,
  };
}

/// The order open beside the list on an expanded window.
final NotifierProvider<SelectedOrder, String?> selectedOrderProvider =
    NotifierProvider<SelectedOrder, String?>(SelectedOrder.new);

class SelectedOrder extends Notifier<String?> {
  @override
  String? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(String? orderId) => state = orderId;
}

/// The status badge each state draws on the iPad frames.
AppBadgeKind padBadgeOf(OrderStatus status) => switch (status) {
  OrderStatus.quoted ||
  OrderStatus.inProgress ||
  OrderStatus.shipped => AppBadgeKind.scheduled,
  OrderStatus.paid || OrderStatus.delivered => AppBadgeKind.active,
  OrderStatus.disputed => AppBadgeKind.tight,
  _ => AppBadgeKind.neutral,
};

/// The Orders list on a medium or expanded window: the inline header, the
/// filter chips and the order cards, or the state in their place. In panes
/// a card opens its order beside the list through [onOpen].
class OrdersPadList extends ConsumerStatefulWidget {
  const OrdersPadList({
    this.inPanes = false,
    this.onOpen,
    this.openId,
    super.key,
  });

  final bool inPanes;
  final ValueChanged<String>? onOpen;

  /// The order open beside the list, its card highlighted.
  final String? openId;

  @override
  ConsumerState<OrdersPadList> createState() => _OrdersPadListState();
}

class _OrdersPadListState extends ConsumerState<OrdersPadList> {
  OrderRole? _chosenRole;
  OrdersFilter _filter = OrdersFilter.all;

  void _open(Order order) {
    final onOpen = widget.onOpen;
    if (onOpen != null) {
      onOpen(order.id);
    } else {
      unawaited(OrderDetailRoute(id: order.id).push<void>(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = ref.watch(ordersViewModelProvider);
    final pages = state.value;
    final orders = pages?.items;
    final role = _chosenRole ?? defaultOrderRole(orders ?? const <Order>[]);
    final hasDesignerSide =
        (pages != null &&
            ref.read(ordersViewModelProvider.notifier).hasDesignerBook) ||
        (orders?.any((order) => order.viewerRole == OrderRole.designer) ??
            false);
    final visible = <Order>[
      for (final order in orders ?? const <Order>[])
        if ((!hasDesignerSide || order.viewerRole == role) &&
            _filter.admits(order.status))
          order,
    ];
    final disambiguate = currenciesClash(<String>[
      for (final order in visible)
        if (order.displayAmountCents != null) order.currency,
    ]);

    final content = switch (state) {
      AsyncData() when orders!.isEmpty && !pages!.hasMore => EmptyStateBody(
        kind: EmptyStateKind.orders,
        onCta: () => const ExploreRoute().go(context),
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
      ),
      AsyncData() when visible.isEmpty && !pages!.hasMore => Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.bag,
            title: l10n.padOrdersNoneTitle,
          ),
        ),
      ),
      AsyncData() => LayoutBuilder(
        builder: (context, box) {
          // Across the region (no list beside an order) the cards stand in
          // as many columns as fit, so the list uses the width (C84).
          final columns = ordersColumns(box.maxWidth, inPanes: widget.inPanes);
          final rows = PagedState<int>(
            items: List<int>.generate(
              (visible.length / columns).ceil(),
              (i) => i,
            ),
            nextCursor: pages!.nextCursor,
            loadingMore: pages.loadingMore,
            loadMoreError: pages.loadMoreError,
          );
          final notifier = ref.read(ordersViewModelProvider.notifier);
          return PagedListView<int>(skeleton: const SizedBox(),
            state: rows,
            skeleton: Padding(
              padding: const EdgeInsets.only(top: AppLayoutTokens.itemGap),
              child: _OrdersSkeleton.row(columns),
            ),
            screenInsets: false,
            padding: const EdgeInsets.fromLTRB(
              kPadInset,
              AppSpaceTokens.s8,
              kPadInset,
              AppSpaceTokens.s32,
            ),
            separatorBuilder: (context, index) =>
                const SizedBox(height: AppLayoutTokens.itemGap),
            onRefresh: () => runAction(context, notifier.refresh),
            onLoadMore: () => unawaited(notifier.loadMore()),
            onRetry: () => unawaited(notifier.retry()),
            itemBuilder: (context, row, index) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayoutTokens.itemGap,
              children: <Widget>[
                for (var i = row * columns; i < (row + 1) * columns; i++)
                  Expanded(
                    child: i < visible.length
                        ? PadOrderCard(
                            order: visible[i],
                            disambiguate: disambiguate,
                            selected:
                                widget.inPanes &&
                                visible[i].id == widget.openId,
                            onPressed: () => _open(visible[i]),
                          )
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          );
        },
      ),
      AsyncError() => Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
          child: StateMessage(
            kind: StateMessageKind.error,
            icon: AppIcons.alertCircle,
            title: l10n.padOrdersLoadFailedTitle,
            body: l10n.padOrdersLoadFailedBody,
            actionLabel: l10n.padTryAgain,
            onAction: () => ref.invalidate(ordersViewModelProvider),
          ),
        ),
      ),
      _ => _OrdersSkeleton(inPanes: widget.inPanes),
    };

    return PadPage(
      title: l10n.tabOrders,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const ProfileRoute().go(context);
        }
      },
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasDesignerSide)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                kPadInset,
                AppSpaceTokens.s8,
                kPadInset,
                0,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AppSegmentedControl<OrderRole>(
                    segments: <(OrderRole, String)>[
                      (OrderRole.customer, l10n.ordersAsCustomer),
                      (OrderRole.designer, l10n.ordersAsDesigner),
                    ],
                    selected: role,
                    onChanged: (role) => setState(() => _chosenRole = role),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: kPadInset),
                children: <Widget>[
                  for (final filter in OrdersFilter.values) ...<Widget>[
                    Center(
                      child: AppChip(
                        label: switch (filter) {
                          OrdersFilter.all => l10n.padOrdersFilterAll,
                          OrdersFilter.active => l10n.padOrdersFilterActive,
                          OrdersFilter.done => l10n.padOrdersFilterDone,
                        },
                        selected: _filter == filter,
                        onPressed: () => setState(() => _filter = filter),
                      ),
                    ),
                    if (filter != OrdersFilter.values.last)
                      const SizedBox(width: AppSpaceTokens.s8),
                  ],
                ],
              ),
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }
}

/// The loading state in the loaded layout: three card blocks.
class _OrdersSkeleton extends StatelessWidget {
  const _OrdersSkeleton({required this.inPanes});

  final bool inPanes;

  /// One row of [columns] skeleton cards, as one loaded row of cards.
  static Widget row(int columns) => Row(
    spacing: AppLayoutTokens.itemGap,
    children: <Widget>[
      for (var i = 0; i < columns; i++) const Expanded(child: _card),
    ],
  );

  static const Widget _card = PadCard(
    child: Row(
      spacing: AppSpaceTokens.s12,
      children: <Widget>[
        AppBone(height: 64, width: 64),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              AppBone(height: 10, width: 180),
              AppBone(height: 10, width: 120),
              AppBone(height: 10, width: 80),
            ],
          ),
        ),
      ],
    ),
  );

  /// The loading list in the loaded list's columns, its rows down the
  /// whole pane or region (C84).
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final columns = ordersColumns(box.maxWidth, inPanes: inPanes);
        return ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            kPadInset,
            AppSpaceTokens.s8,
            kPadInset,
            0,
          ),
          itemCount: 12,
          separatorBuilder: (context, index) =>
              const SizedBox(height: AppLayoutTokens.itemGap),
          itemBuilder: (context, row) => _OrdersSkeleton.row(columns),
        );
      },
    );
  }
}

/// The columns of order cards in a list [width] wide: one beside an open
/// order, else as many [kOrdersCardMin] cards as fit across, up to four.
int ordersColumns(double width, {required bool inPanes}) => inPanes
    ? 1
    : ((width - 2 * kPadInset + AppLayoutTokens.itemGap) /
              (kOrdersCardMin + AppLayoutTokens.itemGap))
          .floor()
          .clamp(1, 4);

/// One order on the iPad Orders list: the look, the title, who it is with,
/// the price and the state badge.
class PadOrderCard extends StatelessWidget {
  const PadOrderCard({
    required this.order,
    required this.disambiguate,
    required this.onPressed,
    this.selected = false,
    super.key,
  });

  final Order order;
  final bool disambiguate;
  final VoidCallback onPressed;

  /// This order is the one open beside the list.
  final bool selected;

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
      selected: selected,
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
                // The price is never cut: the badge drops under it when the
                // two do not fit on one line.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpaceTokens.s8,
                    runSpacing: AppSpaceTokens.s4,
                    children: <Widget>[
                      Text(
                        amount == null
                            ? ''
                            : formatMoney(
                                amount,
                                currency: order.currency,
                                disambiguate: disambiguate,
                              ),
                        maxLines: 1,
                        style: type.price.copyWith(
                          color: colors.textPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      AppBadge(
                        label: statusPillOf(order.status).label(context.l10n),
                        kind: padBadgeOf(order.status),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The Orders list beside an order (or its thread) on an iPad window with
/// room for two panes, portrait included: the list up to [kOrdersListPane]
/// wide and the order or [secondary] to its right (the first order until
/// another is chosen; the panes' bones while the list loads). Orders opened
/// from another screen ([openId]) become the open one. With no orders
/// (Empty, Error) the list stands alone across the region.
class OrdersSplit extends ConsumerStatefulWidget {
  const OrdersSplit({this.openId, this.secondary, super.key});

  final String? openId;

  /// What fills the right pane in place of the open order (an order thread).
  final Widget? secondary;

  @override
  ConsumerState<OrdersSplit> createState() => _OrdersSplitState();
}

class _OrdersSplitState extends ConsumerState<OrdersSplit> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(OrdersSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openId != widget.openId) _open();
  }

  void _open() {
    final id = widget.openId;
    if (id == null) return;
    unawaited(
      Future<void>.microtask(() {
        if (mounted) ref.read(selectedOrderProvider.notifier).select(id);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final orders = ref.watch(ordersViewModelProvider);
    final pages = orders.value;
    final list = pages?.items;
    final loading = list == null && !orders.hasError;
    final solo =
        widget.secondary == null &&
        !loading &&
        (list == null || (list.isEmpty && !pages!.hasMore));
    if (solo) {
      // Empty or Error: the list's header and filters across the region and
      // the state centred in the room below (C84).
      return const OrdersPadList();
    }
    final open = widget.secondary == null && list != null
        ? (ref.watch(selectedOrderProvider) ?? widget.openId ?? list.first.id)
        : null;
    return SplitPanes(
      divider: false,
      ground: context.appColors.bgGround,
      primaryWidth: (width) =>
          listPaneWidth(width, share: kOrdersListShare, max: kOrdersListPane),
      primary: OrdersPadList(
        inPanes: true,
        openId: open,
        onOpen: widget.secondary == null
            ? (id) => ref.read(selectedOrderProvider.notifier).select(id)
            : (id) => unawaited(OrderDetailRoute(id: id).push<void>(context)),
      ),
      secondary:
          widget.secondary ??
          (open == null
              ? const PadPage(title: '', body: PadOrderDetailSkeleton())
              : OrderDetailPad(
                  key: ValueKey<String>(open),
                  orderId: open,
                  inPane: true,
                )),
    );
  }
}
