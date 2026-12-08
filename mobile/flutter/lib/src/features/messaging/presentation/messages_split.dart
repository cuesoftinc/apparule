import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_column.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/group_info_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Messages on an expanded window: the inbox, a third wide, beside the open
/// thread. A thread opened from another screen ([openId]) becomes the open
/// one. The Requests folder opens its first request until another is
/// chosen. A folder with nothing to open (Loading, Empty, Error) is the list
/// alone in a centred column.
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
      request = rows.any((c) => c.id == id);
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
    final rows = ref.watch(requests ? requestsProvider : inboxProvider).value;
    final chosen = ref.watch(selectedConversationProvider);
    final open = chosen ?? (requests ? rows?.firstOrNull?.id : null);
    final ground = context.appColors.bgSurface;
    if (open == null && (rows == null || rows.isEmpty)) {
      return ColoredBox(
        color: ground,
        child: const WindowColumn(child: MessagesScreen(alone: true)),
      );
    }
    final info = ref.watch(openGroupInfoProvider);
    return ColoredBox(
      color: ground,
      child: SplitPanes(
        primaryWidth: (width) => (width / 3).roundToDouble(),
        primary: const MessagesScreen(inPanes: true),
        secondary: open == null
            ? const _NoThread()
            : info == open
            ? GroupInfoScreen(
                key: ValueKey<String>('info-$open'),
                id: open,
                onBack: () =>
                    ref.read(openGroupInfoProvider.notifier).open(null),
              )
            : ChatScreen(
                key: ValueKey<String>(open),
                id: open,
                onBack: () {
                  ref.read(openGroupInfoProvider.notifier).open(null);
                  ref.read(selectedConversationProvider.notifier).select(null);
                },
              ),
      ),
    );
  }
}

class _NoThread extends StatelessWidget {
  const _NoThread();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Its own clear scaffold: after a chat on a pushed thread route closes (a
    // block from the chat), this pane stands in a page with no other one, and
    // the "You blocked" toast the chat showed needs a scaffold to stay on.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Center(
        child: StateMessage(
          kind: StateMessageKind.empty,
          icon: AppIcons.messages,
          title: l10n.messagesSelectTitle,
          body: l10n.messagesSelectBody,
        ),
      ),
    );
  }
}

/// A thread route: the full chat on a phone, the panes with that thread open
/// from expanded windows up.
class ChatEntry extends StatelessWidget {
  const ChatEntry({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context) =>
      hasPanes(context) ? MessagesSplit(openId: id) : ChatScreen(id: id);
}
