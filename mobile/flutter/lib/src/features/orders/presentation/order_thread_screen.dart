import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/grounded_stream.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/orders/presentation/order_thread_card.dart';
import 'package:apparule/src/features/orders/presentation/pad/orders_pad.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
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
    final rows = inbox.value;
    final match = rows?.items.where((c) => c.orderId == orderId).firstOrNull;
    // The row may sit on a later page of the inbox: read on until it shows.
    final searching =
        match == null &&
        rows != null &&
        rows.hasMore &&
        rows.loadMoreError == null;
    if (searching && !rows.loadingMore) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(ref.read(inboxProvider.notifier).loadMore()),
      );
    }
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
        topCard: OrderThreadCard(orderId: orderId),
        showBack: !panes,
      );
      return panes
          ? OrdersSplit(secondary: chat)
          : GroundedStream(ground: context.appColors.bgGround, child: chat);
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
              child: inbox.hasError || (inbox.hasValue && !searching)
                  ? ListView(
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.only(top: 106),
                          child: StateMessage(
                            kind: StateMessageKind.error,
                            icon: AppIcons.alertCircle,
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
