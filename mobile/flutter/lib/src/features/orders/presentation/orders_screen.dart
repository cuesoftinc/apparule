import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/status_pill.dart';
import 'package:apparule/src/core/ui/trailing_cap.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// The [Decided 2026-07-16] status → pill mapping, shared by the C8 list
/// and detail chips.
StatusPillValue statusPillOf(OrderStatus status) => switch (status) {
  OrderStatus.requested => StatusPillValue.requested,
  OrderStatus.quoted => StatusPillValue.quoted,
  OrderStatus.paid => StatusPillValue.paid,
  OrderStatus.inProgress => StatusPillValue.inProgress,
  OrderStatus.shipped => StatusPillValue.shipped,
  OrderStatus.delivered => StatusPillValue.delivered,
  OrderStatus.refunded => StatusPillValue.refunded,
  OrderStatus.declined => StatusPillValue.declined,
  OrderStatus.disputed => StatusPillValue.disputed,
  OrderStatus.cancelled => StatusPillValue.cancelled,
};

/// C8 — orders list: the large-title Orders header, a segmented role switch
/// where the viewer has a designer side, order cards with the ten-state
/// pills, and a contextual action per state. All actions resolve on the
/// detail screen, the single action surface.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  OrderRole? _role;

  @override
  Widget build(BuildContext context) {
    final windowClass = context.windowClass;
    if (windowClass.hasRail) {
      return hasOrderPanes(context)
          ? const OrdersSplit()
          : const OrdersPadList();
    }
    final l10n = context.l10n;
    final state = ref.watch(ordersViewModelProvider);

    return AppScreen(
      heading: l10n.tabOrders,
      onBack: () {
        if (context.canPop()) {
          context.pop();
        } else {
          const ProfileRoute().go(context);
        }
      },
      backLabel: l10n.screenBackLabel,
      body: switch (state) {
        AsyncData(:final value) => _OrdersBody(
          pages: value,
          role: _role ?? defaultOrderRole(value.items),
          onRole: (role) => setState(() => _role = role),
        ),
        AsyncError() => AppLoadFailed(
          message: l10n.screenLoadFailed,
          retryLabel: l10n.screenRetry,
          onRetry: () => ref.invalidate(ordersViewModelProvider),
        ),
        _ => const _OrdersSkeleton(),
      },
    );
  }
}

/// The Orders loading list in the loaded list's layout: the same side and
/// top padding, the same 12 px between cards, and cards of the loaded
/// card's surface, 56 px thumbnail, lines, status pill and action.
class _OrdersSkeleton extends StatelessWidget {
  const _OrdersSkeleton();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: appScrollPadding(context, _listPadding),
        itemCount: 3,
        separatorBuilder: (context, index) => const SizedBox(height: _cardGap),
        itemBuilder: (context, index) => const _OrderCardSkeleton(
          key: ValueKey<String>('orders-skeleton-card'),
        ),
      ),
    );
  }
}

/// The order list's padding and the gap between its cards: the loaded list
/// and its skeleton share them.
const EdgeInsets _listPadding = EdgeInsets.fromLTRB(
  AppLayoutTokens.pageMargin,
  AppLayoutTokens.itemGap,
  AppLayoutTokens.pageMargin,
  AppLayoutTokens.blockGap,
);
const double _cardGap = AppLayoutTokens.itemGap;

/// The look's thumbnail on a card, and the card's own padding.
const double _thumb = 64;
const EdgeInsets _cardPadding = EdgeInsets.all(AppLayoutTokens.cardPadding);

/// One order card before it loads: [_OrderCard]'s surface, padding and
/// spacing around a 56 px thumbnail, two lines, the status pill and the
/// action.
class _OrderCardSkeleton extends StatelessWidget {
  const _OrderCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    return AppSurface(
      padding: _cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              Skeleton.block(width: _thumb, height: _thumb, radius: radii.md),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 180, height: 14),
                    Skeleton.block(width: 120, height: 12),
                    Skeleton.block(width: 80, height: 14),
                  ],
                ),
              ),
              Skeleton.block(width: 64, height: 24, radius: radii.pill),
            ],
          ),
          Skeleton.block(
            width: double.infinity,
            height: 48,
            radius: radii.pill,
          ),
        ],
      ),
    );
  }
}

/// The Figma `Filters` row above the order list.
const double _filterRowHeight = 60;

class _OrdersBody extends ConsumerWidget {
  const _OrdersBody({
    required this.pages,
    required this.role,
    required this.onRole,
  });

  final PagedState<Order> pages;
  final OrderRole role;
  final ValueChanged<OrderRole> onRole;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    // The role switch renders only when a designer side exists: a
    // customer-only viewer sees the plain list.
    final orders = pages.items;
    final hasDesignerSide =
        ref.read(ordersViewModelProvider.notifier).hasDesignerBook ||
        orders.any((order) => order.viewerRole == OrderRole.designer);
    final visible = <Order>[
      for (final order in orders)
        if (!hasDesignerSide || order.viewerRole == role) order,
    ];
    // Two currencies sharing a symbol on this list read US$ and CA$ (C60).
    final disambiguate = currenciesClash(<String>[
      for (final order in visible)
        if (order.displayAmountCents != null) order.currency,
    ]);
    // The C13 KYC-lapse banner: persistent until the payout account
    // re-verifies, since posts stop accepting requests and payouts queue.
    final kycLapsed =
        hasDesignerSide &&
        ref.watch(designerStatusProvider).value?.payoutAccount?.kycState ==
            KycState.lapsed;

    // Three escrow-timeout strikes in 90 days hold the designer's posts from
    // new requests until staff clear it.
    final paused =
        hasDesignerSide &&
        ref.watch(designerStatusProvider).value?.pausedAt != null;

    return Column(
      children: <Widget>[
        if (paused)
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: AppBannerRow(
              title: l10n.pausedBannerTitle,
              message: l10n.pausedBannerLine,
              icon: AppIcons.alertCircle,
              tone: BannerTone.warn,
            ),
          ),
        if (kycLapsed)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppLayoutTokens.itemGap,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: AppBanner(
              tone: BannerTone.warn,
              message: l10n.kycLapsedBanner,
              actionLabel: l10n.kycLapsedReverify,
              onAction: () => const PayoutAccountRoute().push<void>(context),
            ),
          ),
        if (hasDesignerSide)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppLayoutTokens.pageMargin,
              AppLayoutTokens.itemGap,
              AppLayoutTokens.pageMargin,
              0,
            ),
            child: FittedBox(
              // Large text scales or a narrow width shrink the switch
              // instead of overflowing it.
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: AppSegmentedControl<OrderRole>(
                segments: <(OrderRole, String)>[
                  (OrderRole.customer, l10n.ordersAsCustomer),
                  (OrderRole.designer, l10n.ordersAsDesigner),
                ],
                selected: role,
                onChanged: onRole,
              ),
            ),
          ),
        Expanded(
          child: visible.isEmpty && !pages.hasMore
              ? EmptyStateBody(
                  kind: EmptyStateKind.orders,
                  onCta: () => const ExploreRoute().go(context),
                  // The Figma frame centres the state under its 60 dp row of
                  // status chips.
                  padding: const EdgeInsets.only(top: _filterRowHeight),
                  aboveTabBar: true,
                )
              : PagedListView<Order>(
                  state: pages.copyWith(items: visible),
                  skeleton: const Padding(
                    padding: EdgeInsets.only(top: _cardGap),
                    child: _OrderCardSkeleton(),
                  ),
                  padding: _listPadding,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: _cardGap),
                  onRefresh: () => runAction(
                    context,
                    ref.read(ordersViewModelProvider.notifier).refresh,
                  ),
                  onLoadMore: () => unawaited(
                    ref.read(ordersViewModelProvider.notifier).loadMore(),
                  ),
                  onRetry: () => unawaited(
                    ref.read(ordersViewModelProvider.notifier).retry(),
                  ),
                  itemBuilder: (context, order, index) =>
                      _OrderCard(order: order, disambiguate: disambiguate),
                ),
        ),
      ],
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.disambiguate});

  final Order order;
  final bool disambiguate;

  /// The contextual list action per state and role (canvas C8-orders).
  (String, ButtonKind)? _action(BuildContext context) {
    final l10n = context.l10n;
    if (order.viewerRole == OrderRole.customer) {
      return switch (order.status) {
        OrderStatus.quoted when order.quoteCents != null => (
          l10n.ordersPayCta(
            formatMoney(
              order.quoteCents!,
              currency: order.currency,
              disambiguate: disambiguate,
            ),
          ),
          ButtonKind.primary,
        ),
        OrderStatus.shipped => (l10n.ordersConfirmDelivery, ButtonKind.primary),
        OrderStatus.paid ||
        OrderStatus.inProgress ||
        OrderStatus.disputed => (l10n.ordersViewUpdates, ButtonKind.secondary),
        _ => (l10n.ordersViewOrder, ButtonKind.secondary),
      };
    }
    return switch (order.status) {
      OrderStatus.requested => (l10n.ordersSendQuote, ButtonKind.primary),
      _ => (l10n.ordersViewOrder, ButtonKind.secondary),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final action = _action(context);
    final counterparty = order.viewerRole == OrderRole.customer
        ? l10n.ordersDesignerLine(order.designer.username)
        : l10n.ordersCustomerLine(order.customer.username);
    final amount = order.displayAmountCents;

    void open() => OrderDetailRoute(id: order.id).push<void>(context);

    return AppSurface(
      padding: _cardPadding,
      onPressed: open,
      semanticLabel: '${order.orderNumber} ${order.post.caption}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(radii.md),
                child: SizedBox.square(
                  dimension: _thumb,
                  child: ColoredBox(
                    color: colors.bgRaised,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Center(
                          child: Icon(
                            AppIcons.shirt,
                            size: 22,
                            color: colors.textSecondary,
                          ),
                        ),
                        if (order.post.thumbUrl.trim().isNotEmpty)
                          SkeletonImage(
                            image: seedMediaImage(order.post.thumbUrl),
                          ),
                      ],
                    ),
                  ),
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
                    Text(
                      counterparty,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s8),
                    // The price and the state share a line, so the title and
                    // the counterparty keep the card's width.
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
                            style: typography.bodyStrong.copyWith(
                              color: colors.textPrimary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        AppTrailingCap(
                          child: StatusPill(status: statusPillOf(order.status)),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (action != null)
            // The face is the standard 44; the target is 48.
            ButtonTouchTarget(
              child: Button(
                label: action.$1,
                kind: action.$2,
                expand: true,
                onPressed: open,
              ),
            ),
        ],
      ),
    );
  }
}
