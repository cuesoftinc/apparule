import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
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
    if (match != null) return ChatEntry(id: match.id);
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            AppHeader(
              style: AppHeaderStyle.chat,
              onBack: () => context.canPop()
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
  }
}
