import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The side of the Orders list that failed to load while the other listed:
/// the customer and designer lists load independently, so one failing never
/// hides the other.
Set<OrderRole> failedOrderSides(WidgetRef ref) {
  ref.watch(ordersViewModelProvider);
  return ref.read(ordersViewModelProvider.notifier).failedSides;
}

/// The inline error over the Orders list for each side that failed to load,
/// with Retry: it reads both sides again and keeps the loaded list showing
/// meanwhile.
class OrdersSideFailedBanners extends ConsumerWidget {
  const OrdersSideFailedBanners({this.padding = EdgeInsets.zero, super.key});

  /// Around each banner.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = failedOrderSides(ref);
    if (failed.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final role in OrderRole.values)
          if (failed.contains(role))
            Padding(
              padding: padding,
              child: AppBanner(
                tone: BannerTone.error,
                message: switch (role) {
                  OrderRole.customer => l10n.ordersCustomerSideFailed,
                  OrderRole.designer => l10n.ordersDesignerSideFailed,
                },
                actionLabel: l10n.screenRetry,
                onAction: () => unawaited(
                  runAction(
                    context,
                    ref.read(ordersViewModelProvider.notifier).refresh,
                  ),
                ),
              ),
            ),
      ],
    );
  }
}
