import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/grounded_stream.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/group_info_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_card.dart';
import 'package:apparule/src/features/orders/presentation/order_thread_card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Messages on an expanded window (840 and up; a medium window shows the
/// inbox or the thread one at a time): the inbox, a third wide (300 to
/// [kMessagesListPaneMax]), beside the open thread. A thread opened from
/// another screen ([openId]) becomes the open one; with none chosen the
/// thread pane shows the Your messages prompt and nothing is marked read.
/// While the folder loads, both panes show their bones; a folder with
/// nothing to open (Empty, Error) keeps both panes, its state in the list.
class MessagesSplit extends ConsumerStatefulWidget {
  const MessagesSplit({this.openId, super.key});

  final String? openId;

  @override
  ConsumerState<MessagesSplit> createState() => _MessagesSplitState();
}

class _MessagesSplitState extends ConsumerState<MessagesSplit> {
  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(MessagesSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openId != widget.openId) _open();
  }

  void _open() {
    final id = widget.openId;
    if (id == null) return;
    unawaited(_select(id));
  }

  /// Opens [id]; a thread from the Requests folder also switches the list to
  /// that folder.
  Future<void> _select(String id) async {
    var request = false;
    try {
      final rows = await ref.read(requestsProvider.future);
      request = rows.items.any((c) => c.id == id);
    } on Object {
      request = false;
    }
    if (!mounted) return;
    ref.read(openGroupInfoProvider.notifier).open(null);
    if (request) {
      ref.read(messagesFolderProvider.notifier).select(MessagesFolder.requests);
    }
    ref.read(selectedConversationProvider.notifier).select(id);
  }

  @override
  Widget build(BuildContext context) {
    final folder = ref.watch(messagesFolderProvider);
    final requests = folder == MessagesFolder.requests;
    final list = ref.watch(requests ? requestsProvider : inboxProvider);
    final rows = list.value?.items;
    // Nothing opens by itself: opening a thread marks it read, so the pane
    // shows the prompt until a row is chosen.
    final open = ref.watch(selectedConversationProvider);
    final ground = context.appColors.bgSurface;
    final loading = rows == null && !list.hasError;
    final info = ref.watch(openGroupInfoProvider);
    return ColoredBox(
      color: ground,
      child: SplitPanes(
        primaryWidth: (width) =>
            listPaneWidth(width, max: kMessagesListPaneMax),
        primary: const MessagesScreen(inPanes: true),
        secondary: open == null
            ? (loading ? const _ThreadSkeleton() : const _YourMessages())
            : info == open
            ? GroupInfoScreen(
                key: ValueKey<String>('info-$open'),
                id: open,
                onBack: () =>
                    ref.read(openGroupInfoProvider.notifier).open(null),
              )
            : _thread(open, rows),
      ),
    );
  }

  /// The open thread; an order thread keeps its Ground and its summary card
  /// wherever it is opened from.
  Widget _thread(String open, List<ConversationSummary>? rows) {
    final orderId = rows?.where((c) => c.id == open).firstOrNull?.orderId;
    return ChatScreen(
      key: ValueKey<String>(open),
      id: open,
      showBack: false,
      ground: orderId == null ? null : context.appColors.bgGround,
      topCard: orderId == null ? null : OrderThreadCard(orderId: orderId),
      onBack: () {
        ref.read(openGroupInfoProvider.notifier).open(null);
        ref.read(selectedConversationProvider.notifier).select(null);
      },
    );
  }
}

/// The widest the inbox pane gets beside the thread.
const double kMessagesListPaneMax = kListPaneMax;

/// The thread pane with no conversation chosen: the web's Your messages
/// prompt with New Message.
class _YourMessages extends StatelessWidget {
  const _YourMessages();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: Center(
        child: StateMessage(
          kind: StateMessageKind.empty,
          icon: AppIcons.messages,
          title: l10n.messagesPromptTitle,
          body: l10n.messagesPromptBody,
          actionLabel: l10n.messagesEmptyAction,
          onAction: () => unawaited(openNewMessage(context)),
        ),
      ),
    );
  }
}

/// The thread pane while the inbox loads: the loaded chat's header and
/// bubbles as bones, so the panes keep their layout.
class _ThreadSkeleton extends StatelessWidget {
  const _ThreadSkeleton();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const SizedBox(
              height: 56,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
                child: Row(
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    AppBone(width: 36, height: 36, circle: true),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s6,
                      children: <Widget>[
                        AppBone(width: 120, height: 10),
                        AppBone(width: 72, height: 8),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                children: const <Widget>[
                  SkeletonRow(kind: SkeletonRowKind.bubbleReceived),
                  SkeletonRow(kind: SkeletonRowKind.bubbleSent),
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

/// A thread route: the full chat on a phone, and on a medium window the one
/// thread in a centred column with Back; the panes with that thread open on
/// an expanded window. A thread chosen in the panes stays the open one when
/// the window narrows.
class ChatEntry extends ConsumerWidget {
  const ChatEntry({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (hasPanes(context)) return MessagesSplit(openId: id);
    final chosen = ref.watch(selectedConversationProvider);
    return GroundedStream(
      ground: context.appColors.bgSurface,
      child: ChatScreen(id: chosen ?? id),
    );
  }
}
