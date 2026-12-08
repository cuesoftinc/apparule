import 'dart:async';

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/app_screen.dart' show AppBone;
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/group_info_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Messages on an iPad window with room for two panes (portrait too): the
/// inbox, a third wide (300 to [kMessagesListPaneMax]), beside the open
/// thread. A thread opened from another screen ([openId]) becomes the open
/// one; otherwise the folder's newest thread is open, so the thread pane is
/// never empty. While the folder loads, both panes show their bones; a
/// folder with nothing to open (Empty, Error) is the list's header across
/// the region with the state centred under it.
class MessagesSplit extends ConsumerStatefulWidget {
  const MessagesSplit({this.openId, super.key});

  final String? openId;

  @override
  ConsumerState<MessagesSplit> createState() => _MessagesSplitState();
}

class _MessagesSplitState extends ConsumerState<MessagesSplit> {
  /// The thread its own chat closed (a block, a delete, leaving a group):
  /// the pane passes to the newest other thread and never reopens it.
  String? _closed;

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
    final list = ref.watch(requests ? requestsProvider : inboxProvider);
    final rows = list.value;
    final chosen = ref.watch(selectedConversationProvider);
    // The newest thread of the folder is open until another is chosen, so
    // the detail pane is never empty beside a list with rows.
    final open =
        chosen ?? rows?.where((row) => row.id != _closed).firstOrNull?.id;
    final ground = context.appColors.bgSurface;
    final loading = rows == null && !list.hasError;
    if (open == null && !loading) {
      // Empty or Error: the list's header across the region and the state
      // centred in the room below (C84).
      return ColoredBox(
        color: ground,
        child: const MessagesScreen(alone: true),
      );
    }
    final info = ref.watch(openGroupInfoProvider);
    return ColoredBox(
      color: ground,
      child: SplitPanes(
        primaryWidth: (width) =>
            listPaneWidth(width, max: kMessagesListPaneMax),
        primary: const MessagesScreen(inPanes: true),
        secondary: open == null
            ? const _ThreadSkeleton()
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
                showBack: false,
                onBack: () {
                  ref.read(openGroupInfoProvider.notifier).open(null);
                  setState(() => _closed = open);
                  ref.read(selectedConversationProvider.notifier).select(null);
                },
              ),
      ),
    );
  }
}

/// The widest the inbox pane gets beside the thread.
const double kMessagesListPaneMax = 360;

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

/// A thread route: the full chat on a phone (and across the region of a
/// tablet too narrow for two panes), the panes with that thread open on an
/// iPad.
class ChatEntry extends StatelessWidget {
  const ChatEntry({required this.id, super.key});

  final String id;

  @override
  Widget build(BuildContext context) =>
      hasPanes(context) ? MessagesSplit(openId: id) : ChatScreen(id: id);
}
