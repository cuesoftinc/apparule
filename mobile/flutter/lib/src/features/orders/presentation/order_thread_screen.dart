import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/orders/presentation/pad/order_detail_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/features/orders/presentation/pad/pad_page.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The order thread: the Inbox row of kind Order opens the conversation that
/// lives in the order, drawn by the same Chat screen with its Order card.
class OrderThreadScreen extends ConsumerWidget {
  const OrderThreadScreen({required this.orderId, super.key});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final inbox = ref.watch(inboxProvider);
    final match = inbox.value?.where((c) => c.orderId == orderId).firstOrNull;
    final windowClass = context.windowClass;
    final pad = windowClass.hasRail;
    if (match != null) {
      if (!pad) return ChatEntry(id: match.id);
      // Beside the Orders list the list's Back leaves the thread, so the
      // thread draws none of its own: one Back per window.
      final panes = hasOrderPanes(context);
      final chat = ChatScreen(
        id: match.id,
        ground: context.appColors.bgGround,
        topCard: _ThreadCard(orderId: orderId),
        showBack: !panes,
      );
      return panes ? OrdersSplit(secondary: chat) : chat;
    }
    final panes = pad && hasOrderPanes(context);
    final fallback = Scaffold(
      backgroundColor: pad
          ? context.appColors.bgGround
          : context.appColors.bgSurface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            AppHeader(
              style: AppHeaderStyle.chat,
              onBack: panes
                  ? null
                  : () => context.canPop()
                        ? context.pop()
                        : const MessagesRoute().go(context),
              backLabel: l10n.chatBackLabel,
            ),
            Expanded(
              child: inbox.hasError || inbox.hasValue
                  ? ListView(
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 106),
                          child: StateMessage(
                            kind: StateMessageKind.error,
                            icon: LucideIcons.circleAlert,
                            title: l10n.chatLoadErrorTitle,
                            body: l10n.chatLoadErrorBody,
                            actionLabel: l10n.messagesErrorAction,
                            onAction: () => ref.invalidate(inboxProvider),
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      physics: const NeverScrollableScrollPhysics(),
                      children: const <Widget>[
                        SkeletonRow(kind: SkeletonRowKind.bubbleReceived),
                        SkeletonRow(kind: SkeletonRowKind.bubbleSent),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
    return panes ? OrdersSplit(secondary: fallback) : fallback;
  }
}

/// The order's summary card under an order thread's header.
class _ThreadCard extends ConsumerWidget {
  const _ThreadCard({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final order = ref
        .watch(ordersViewModelProvider)
        .value
        ?.where((o) => o.id == orderId)
        .firstOrNull;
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
