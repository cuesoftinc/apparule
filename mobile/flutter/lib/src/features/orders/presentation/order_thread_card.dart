import 'dart:async' show unawaited;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_view_model.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The order's summary card under an order thread's header, wherever the
/// thread is drawn (the Messages panes or its own page).
class OrderThreadCard extends ConsumerWidget {
  const OrderThreadCard({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final listed = ref
        .watch(ordersViewModelProvider)
        .value
        ?.items
        .where((o) => o.id == orderId)
        .firstOrNull;
    // An order past the pages loaded so far is read on its own.
    final order =
        listed ?? ref.watch(orderDetailViewModelProvider(orderId)).value?.order;
    if (order == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        kPadInset,
        AppSpaceTokens.s8,
        kPadInset,
        0,
      ),
      child: PadOrderSummary(
        order: order,
        onPressed: () =>
            unawaited(OrderDetailRoute(id: order.id).push<void>(context)),
      ),
    );
  }
}
