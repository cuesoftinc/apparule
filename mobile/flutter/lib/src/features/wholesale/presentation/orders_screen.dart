import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/wholesale/domain/wholesale_models.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The word for where an order stands.
String orderStateLabel(BuildContext context, OrderState state) {
  final l10n = context.l10n;
  return switch (state) {
    OrderState.requested => l10n.orderStateRequested,
    OrderState.accepted => l10n.orderStateAccepted,
    OrderState.declined => l10n.orderStateDeclined,
    OrderState.cancelled => l10n.orderStateCancelled,
    OrderState.fulfilled => l10n.orderStateFulfilled,
  };
}

AppBadgeKind orderBadgeKind(OrderState state) => switch (state) {
  OrderState.requested => AppBadgeKind.inReview,
  OrderState.accepted => AppBadgeKind.active,
  OrderState.declined => AppBadgeKind.rejected,
  OrderState.cancelled => AppBadgeKind.ended,
  OrderState.fulfilled => AppBadgeKind.fitsYou,
};

/// The glyph an order state's badge draws (the campaign Active play glyph
/// does not mean an accepted order).
IconData orderStateIcon(OrderState state) => switch (state) {
  OrderState.requested => AppIcons.clock,
  OrderState.accepted => AppIcons.circleCheck,
  OrderState.declined => AppIcons.block,
  OrderState.cancelled => AppIcons.close,
  OrderState.fulfilled => AppIcons.bag,
};

/// The word for where a sample request stands.
String sampleStateLabel(BuildContext context, SampleState state) {
  final l10n = context.l10n;
  return switch (state) {
    SampleState.requested => l10n.orderStateRequested,
    SampleState.approved => l10n.sampleStateApproved,
    SampleState.shipped => l10n.sampleStateShipped,
    SampleState.declined => l10n.orderStateDeclined,
  };
}

AppBadgeKind sampleBadgeKind(SampleState state) => switch (state) {
  SampleState.requested => AppBadgeKind.inReview,
  SampleState.approved => AppBadgeKind.active,
  SampleState.shipped => AppBadgeKind.fitsYou,
  SampleState.declined => AppBadgeKind.rejected,
};

/// The glyph a sample request's badge draws.
IconData sampleStateIcon(SampleState state) => switch (state) {
  SampleState.requested => AppIcons.clock,
  SampleState.approved => AppIcons.circleCheck,
  SampleState.shipped => AppIcons.send,
  SampleState.declined => AppIcons.block,
};

/// Every order and sample request the account is a party to, as buyer or as
/// designer, newest first; a row opens its detail.
class WholesaleOrdersScreen extends ConsumerStatefulWidget {
  const WholesaleOrdersScreen({super.key});

  @override
  ConsumerState<WholesaleOrdersScreen> createState() =>
      _WholesaleOrdersScreenState();
}

class _WholesaleOrdersScreenState extends ConsumerState<WholesaleOrdersScreen> {
  bool _samples = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return CapabilityGate(
      capability: Capability.pressBuyers,
      child: LivePage(
        title: l10n.wholesaleOrdersTitle,
        body: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s16),
              child: AppSegmentedControl<bool>(
                selected: _samples,
                onChanged: (samples) => setState(() => _samples = samples),
                segments: <(bool, String)>[
                  (false, l10n.wholesaleTabOrders),
                  (true, l10n.wholesaleTabSamples),
                ],
              ),
            ),
            Expanded(child: _samples ? const _Samples() : const _Orders()),
          ],
        ),
      ),
    );
  }
}

class _Orders extends ConsumerWidget {
  const _Orders();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final orders = ref.watch(wholesaleOrdersProvider);
    return switch (orders) {
      AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
        LiveStateView.empty(
          icon: AppIcons.bag,
          title: l10n.wholesaleOrdersEmpty,
        ),
      AsyncValue(:final value?) => PagedChildrenView<WholesaleOrder>(
        state: value,
        notifier: ref.read(wholesaleOrdersProvider.notifier),
        skeleton: const AppFlatRowSkeleton(value: true),
        padding: EdgeInsets.zero,
        screenInsets: false,
        systemPadding: true,
        children: <Widget>[
          for (final order in value.items)
            AppFlatRow(
              icon: AppIcons.bag,
              title: order.counterpartName,
              detail: l10n.wholesaleOrderSummary(
                order.totalUnits,
                formatMoney(order.totalMinor, currency: order.currency),
              ),
              value: orderStateLabel(context, order.state),
              onPressed: () => unawaited(
                WholesaleOrderRoute(id: order.id).push<void>(context),
              ),
            ),
        ],
      ),
      AsyncError() => LiveLoadFailed(
        title: l10n.wholesaleOrdersLoadFailed,
        onRetry: () => ref.invalidate(wholesaleOrdersProvider),
      ),
      _ => const AppFlatSkeleton(value: true),
    };
  }
}

class _Samples extends ConsumerWidget {
  const _Samples();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final samples = ref.watch(sampleRequestsProvider);
    return switch (samples) {
      AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
        LiveStateView.empty(
          icon: AppIcons.shirt,
          title: l10n.wholesaleSamplesEmpty,
        ),
      AsyncValue(:final value?) => PagedChildrenView<SampleRequest>(
        state: value,
        notifier: ref.read(sampleRequestsProvider.notifier),
        skeleton: const AppFlatRowSkeleton(value: true),
        padding: EdgeInsets.zero,
        screenInsets: false,
        systemPadding: true,
        children: <Widget>[
          for (final sample in value.items)
            AppFlatRow(
              icon: AppIcons.shirt,
              title: sample.caption.isEmpty
                  ? sample.counterpartName
                  : sample.caption,
              detail: <String>[
                sample.counterpartName,
                l10n.wholesaleQtySize(sample.sizeLabel),
              ].join(' · '),
              value: sampleStateLabel(context, sample.state),
              onPressed: () => unawaited(
                SampleRequestRoute(id: sample.id).push<void>(context),
              ),
            ),
        ],
      ),
      AsyncError() => LiveLoadFailed(
        title: l10n.wholesaleOrdersLoadFailed,
        onRetry: () => ref.invalidate(sampleRequestsProvider),
      ),
      _ => const AppFlatSkeleton(value: true),
    };
  }
}
