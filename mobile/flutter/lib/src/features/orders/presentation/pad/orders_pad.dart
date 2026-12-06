import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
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

/// The Orders list's pane width beside an order on an expanded window.
const double kOrdersListPane = 380;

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
  const OrdersPadList({this.inPanes = false, this.onOpen, super.key});

  final bool inPanes;
  final ValueChanged<String>? onOpen;

  @override
  ConsumerState<OrdersPadList> createState() => _OrdersPadListState();
}

class _OrdersPadListState extends ConsumerState<OrdersPadList> {
  OrderRole _role = OrderRole.customer;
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
    final orders = state.value;
    final hasDesignerSide =
        orders?.any((order) => order.viewerRole == OrderRole.designer) ?? false;
    final visible = <Order>[
      for (final order in orders ?? const <Order>[])
        if ((!hasDesignerSide || order.viewerRole == _role) &&
            _filter.admits(order.status))
          order,
    ];
    final disambiguate = currenciesClash(<String>[
      for (final order in visible)
        if (order.displayAmountCents != null) order.currency,
    ]);

    final content = switch (state) {
      AsyncData() when orders!.isEmpty => EmptyStateBody(
        kind: EmptyStateKind.orders,
        onCta: () => const ExploreRoute().go(context),
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
      ),
      AsyncData() when visible.isEmpty => Center(
        child: Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s40),
          child: StateMessage(
            kind: StateMessageKind.empty,
            icon: AppIcons.bag,
            title: l10n.padOrdersNoneTitle,
          ),
        ),
      ),
      AsyncData() => ListView.separated(
        padding: const EdgeInsets.fromLTRB(
          kPadInset,
          AppSpaceTokens.s8,
          kPadInset,
          AppSpaceTokens.s32,
        ),
        itemCount: visible.length,
        separatorBuilder: (context, index) =>
            const SizedBox(height: AppSpaceTokens.s16),
        itemBuilder: (context, index) => PadOrderCard(
          order: visible[index],
          disambiguate: disambiguate,
          onPressed: () => _open(visible[index]),
        ),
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
      _ => const _OrdersSkeleton(),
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
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: AppSegmentedControl<OrderRole>(
                    segments: <(OrderRole, String)>[
                      (OrderRole.customer, l10n.ordersAsCustomer),
                      (OrderRole.designer, l10n.ordersAsDesigner),
                    ],
                    selected: _role,
                    onChanged: (role) => setState(() => _role = role),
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
  const _OrdersSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        kPadInset,
        AppSpaceTokens.s8,
        kPadInset,
        0,
      ),
      children: <Widget>[
        for (var i = 0; i < 3; i++)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpaceTokens.s16),
            child: PadCard(
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  AppBone(height: 64, width: 64),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      AppBone(height: 10, width: 180),
                      AppBone(height: 10, width: 120),
                      AppBone(height: 10, width: 80),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// One order on the iPad Orders list: the look, the title, who it is with,
/// the price and the state badge.
class PadOrderCard extends StatelessWidget {
  const PadOrderCard({
    required this.order,
    required this.disambiguate,
    required this.onPressed,
    super.key,
  });

  final Order order;
  final bool disambiguate;
  final VoidCallback onPressed;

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
                    ),
                    AppBadge(
                      label: statusPillOf(order.status).label,
                      kind: padBadgeOf(order.status),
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

/// The Orders list beside an order (or its thread) on an expanded window:
/// the list [kOrdersListPane] wide and the order, [secondary] or an empty
/// pane to its right. Orders opened from another screen ([openId]) become
/// the open one.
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
    final list = orders.value;
    final solo = widget.secondary == null && (list == null || list.isEmpty);
    if (solo) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 561),
          child: const OrdersPadList(),
        ),
      );
    }
    final open = widget.secondary == null
        ? (ref.watch(selectedOrderProvider) ?? widget.openId ?? list!.first.id)
        : null;
    return SplitPanes(
      divider: false,
      ground: context.appColors.bgGround,
      primaryWidth: (width) => kOrdersListPane,
      primary: OrdersPadList(
        inPanes: true,
        onOpen: widget.secondary == null
            ? (id) => ref.read(selectedOrderProvider.notifier).select(id)
            : (id) => unawaited(OrderDetailRoute(id: id).push<void>(context)),
      ),
      secondary:
          widget.secondary ??
          OrderDetailPad(key: ValueKey<String>(open!), orderId: open),
    );
  }
}
