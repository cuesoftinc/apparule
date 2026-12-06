import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Messages on the iPad: the inbox beside the open thread. Medium windows
/// give the list 272, expanded ones a third. A thread opened from another
/// screen ([openId]) becomes the open one.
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
    unawaited(
      Future<void>.microtask(() {
        if (mounted) ref.read(selectedConversationProvider.notifier).select(id);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(selectedConversationProvider);
    final expanded = context.windowClass.isExpanded;
    return SplitPanes(
      primaryWidth: (width) => expanded ? (width / 3).roundToDouble() : 272,
      primary: const MessagesScreen(inPanes: true),
      secondary: open == null
          ? const _NoThread()
          : ChatScreen(
              key: ValueKey<String>(open),
              id: open,
              onBack: () =>
                  ref.read(selectedConversationProvider.notifier).select(null),
            ),
    );
  }
}

class _NoThread extends StatelessWidget {
  const _NoThread();

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.messages,
        title: l10n.messagesSelectTitle,
        body: l10n.messagesSelectBody,
      ),
    );
  }
}

/// A thread route: the full chat on a phone, the panes with that thread open
/// from medium windows up.
class ChatEntry extends StatelessWidget {
  const ChatEntry({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context) =>
      hasPanes(context) ? MessagesSplit(openId: id) : ChatScreen(id: id);
}
