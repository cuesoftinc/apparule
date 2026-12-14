import 'dart:async' show Timer, unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chat_thread_view.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/message_bubble.dart' as ui;
import 'package:apparule/src/core/ui/request_banner.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/messaging/presentation/group_info_screen.dart';
import 'package:apparule/src/features/messaging/presentation/message_actions.dart';
import 'package:apparule/src/features/messaging/presentation/message_cards.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Chat: the Figma `Chat` frames. The header with the person (or group),
/// the thread with its date dividers, bubbles, Shared Look and Order cards,
/// story replies and the typing bubble, and the composer; plus the request
/// strip, the intro of an empty chat, the load error banner, the Not sent
/// state and the removed-from-group composer.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({
    required this.id,
    this.onBack,
    this.showBack = true,
    this.ground,
    this.topCard,
    super.key,
  });

  final String id;

  /// The page ground in place of the Surface (an order thread's Ground).
  final Color? ground;

  /// A card under the header, over the thread (an order thread's summary).
  final Widget? topCard;

  /// Replaces leaving the route: the iPad panes close the open thread.
  final VoidCallback? onBack;

  /// Whether the header draws its Back button; a thread beside its list in
  /// the iPad panes draws none (C84).
  final bool showBack;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen>
    with WidgetsBindingObserver {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  ConversationThread? _thread;
  bool _loadFailed = false;
  bool _gone = false;
  bool _refreshFailed = false;
  final List<Message> _pending = <Message>[];
  int _sequence = 0;
  MessagingRestriction? _restriction;
  bool _reviewAsked = false;

  /// The socket's tie to this thread: a ping reads it again, and while the
  /// socket is down it is read every 5 seconds.
  RealtimeLink? _link;
  Timer? _typingClear;
  bool _typing = false;
  DateTime _typedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Photos chosen and not yet sent, as paths or bundled samples.
  final List<String> _staged = <String>[];

  /// The message a reply is being written to.
  Message? _replyTo;

  ConversationRepository get _repo => ref.read(conversationRepositoryProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    unawaited(_loadRestriction());
    _link = RealtimeLink(
      client: ref.read(realtimeClientProvider),
      onFrame: _onFrame,
      onPoll: () {
        if (_thread != null) unawaited(_sync());
      },
      pollEvery: threadPollEvery,
    )..start();
    _controller.addListener(_onComposerChanged);
  }

  /// How often a thread is read while the socket is down.
  static const Duration threadPollEvery = Duration(seconds: 5);

  void _onFrame(RealtimeFrame frame) {
    if (frame.conversationId != widget.id) return;
    if (frame.type == 'inbox.updated') {
      unawaited(_sync());
    } else if (frame.type == 'typing') {
      _typingClear?.cancel();
      if (!_typing && mounted) setState(() => _typing = true);
      _typingClear = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _typing = false);
      });
    }
  }

  /// One typing frame goes out every few seconds while the person types.
  void _onComposerChanged() {
    if (_controller.text.isEmpty) return;
    final now = ref.read(clockProvider)();
    if (now.difference(_typedAt) < const Duration(seconds: 3)) return;
    final sent = ref.read(realtimeClientProvider).send(<String, Object?>{
      't': 'typing',
      'conversation_id': widget.id,
    });
    if (sent) _typedAt = now;
  }

  /// A staff restriction on the viewer's messaging (Messaging Restricted).
  Future<void> _loadRestriction() async {
    try {
      final restriction = await ref
          .read(safetyRepositoryProvider)
          .restrictionFor('');
      if (mounted) setState(() => _restriction = restriction);
    } on Object {
      // No read leaves the composer to the thread's own flag.
    }
  }

  Future<void> _askForReview() async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _reviewAsked = true);
    try {
      await ref.read(safetyRepositoryProvider).askForReview();
      showAppToastOn(
        messenger,
        l10n.safetyRestrictedAsked,
        kind: ToastKind.success,
      );
    } on Object {
      if (mounted) setState(() => _reviewAsked = false);
      showAppToastOn(
        messenger,
        l10n.safetyRestrictedAskFailed,
        kind: ToastKind.error,
      );
    }
  }

  @override
  void dispose() {
    _link?.dispose();
    _typingClear?.cancel();
    _controller.removeListener(_onComposerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _thread != null) {
      unawaited(_sync());
    }
  }

  /// Shows [change] on the message at once, sends it, and puts the thread
  /// back with a short toast when the send fails; the thread is re-read
  /// when it lands.
  Future<void> _applyToMessage(
    String id,
    Message Function(Message) change,
    Future<void> Function() send,
  ) async {
    final before = ref.read(chatMessagesProvider(widget.id)).value?.items;
    _messages.edit(id, change);
    final ok = await runAction(
      context,
      send,
      rollback: () {
        if (mounted && before != null) _messages.mutate((_) => before);
      },
    );
    if (ok && mounted) await _sync();
  }

  Future<void> _load() async {
    try {
      final thread = await _repo.thread(widget.id);
      if (!mounted) return;
      setState(() {
        _thread = thread;
        _loadFailed = false;
        _refreshFailed = false;
      });
      _touchInbox();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        if (_thread == null) {
          // A chat the engine no longer shows this person (blocked, or never
          // theirs) is gone, not a failed read.
          _gone = isNotFound(error) || isNoAccess(error);
          _loadFailed = !_gone;
        } else {
          _refreshFailed = true;
        }
      });
    }
  }

  /// The inbox rows follow what this thread read or sent, the pages already
  /// loaded kept.
  void _touchInbox() {
    ref.invalidate(messagesUnreadCountProvider);
    catchUpInbox(ref);
  }

  ChatMessagesNotifier get _messages =>
      ref.read(chatMessagesProvider(widget.id).notifier);

  /// A ping or a poll: the header again and the newest page folded into the
  /// loaded messages, never the whole thread.
  Future<void> _sync() async {
    await _load();
    try {
      await _messages.catchUp();
    } on Object {
      if (mounted && _thread != null) setState(() => _refreshFailed = true);
    }
  }

  /// A message of the viewer's the server accepted (or refused, as Failed)
  /// takes the place of its pending bubble.
  void _settle(Message pending, Message sent) {
    if (!mounted) return;
    _messages.put(sent);
    setState(() => _pending.removeWhere((m) => m.id == pending.id));
    _touchInbox();
  }

  Future<void> _send(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty && _staged.isEmpty) return;
    _controller.clear();
    final photos = List<String>.of(_staged);
    final replyTo = _replyTo;
    final pending = Message(
      id: 'pending-${_sequence++}',
      author: '',
      kind: photos.isEmpty ? MessageKind.text : MessageKind.photo,
      at: ref.read(clockProvider)(),
      text: trimmed.isEmpty ? null : trimmed,
      mine: true,
      state: MessageState.sending,
      photos: photos,
      quote: replyTo == null ? null : _quoteOf(replyTo),
    );
    _pendingReply[pending.id] = replyTo?.id;
    setState(() {
      _pending.add(pending);
      _staged.clear();
      _replyTo = null;
    });
    await _deliver(pending);
  }

  final Map<String, String?> _pendingReply = <String, String?>{};

  MessageQuote _quoteOf(Message m) => MessageQuote(
    id: m.id,
    author: m.mine
        ? context.l10n.chatQuoteYou
        : _thread?.memberNames[m.author] ?? m.author,
    preview: m.kind == MessageKind.photo && (m.text ?? '').isEmpty
        ? context.l10n.chatQuotePhoto
        : m.text ?? '',
  );

  Future<void> _deliver(Message pending) async {
    final trimmed = pending.text ?? '';
    final replyId = _pendingReply[pending.id];
    try {
      if (pending.kind == MessageKind.photo) {
        final sent = await _repo.sendPhotos(
          widget.id,
          pending.photos,
          text: trimmed,
          replyToId: replyId,
        );
        _settle(pending, sent);
        return;
      }
      // The look Message Designer attached goes out first, as a card.
      final attached = ref.read(attachedLookProvider)[widget.id];
      if (attached != null) {
        final card = await _repo.sendPost(widget.id, attached);
        if (mounted) _messages.put(card);
        ref.read(attachedLookProvider.notifier).clear(widget.id);
      }
      final sent = await _repo.send(widget.id, trimmed, replyToId: replyId);
      _settle(pending, sent);
    } on Object catch (error) {
      if (!mounted) return;
      if (isRateLimited(error)) {
        showAppToast(
          context,
          context.l10n.slowDownMessages,
          kind: ToastKind.error,
        );
      }
      setState(() {
        final i = _pending.indexWhere((m) => m.id == pending.id);
        if (i >= 0) _pending[i] = pending.copyWith(state: MessageState.failed);
      });
    }
  }

  Future<void> _retry(String messageId) async {
    final i = _pending.indexWhere((m) => m.id == messageId);
    if (i >= 0) {
      final failed = _pending[i];
      setState(
        () => _pending[i] = failed.copyWith(state: MessageState.sending),
      );
      await _deliver(failed);
      return;
    }
    final sent = await _repo.retry(widget.id, messageId);
    if (!mounted) return;
    _messages.put(sent, replacing: messageId);
    _touchInbox();
  }

  static const int _maxPhotos = 10;

  void _stage(List<String> paths) {
    final room = _maxPhotos - _staged.length;
    if (paths.length > room) {
      showAppToast(
        context,
        context.l10n.chatPhotosLimit,
        kind: ToastKind.error,
      );
    }
    setState(() => _staged.addAll(paths.take(room)));
    _focus.requestFocus();
  }

  Future<void> _fromLibrary() async {
    final room = _maxPhotos - _staged.length;
    if (room <= 0) {
      showAppToast(
        context,
        context.l10n.chatPhotosLimit,
        kind: ToastKind.error,
      );
      return;
    }
    final picked = await ref
        .read(mediaPickerServiceProvider)
        .pickImages(limit: room);
    if (mounted && picked.isNotEmpty) {
      _stage(<String>[for (final p in picked) p.url]);
    }
  }

  Future<void> _fromCamera() async {
    final photo = await ref.read(mediaPickerServiceProvider).takePhoto();
    if (mounted && photo != null) _stage(<String>[photo.url]);
  }

  void _replyTo_(Message m) {
    setState(() => _replyTo = m);
    _focus.requestFocus();
  }

  /// The strips in the composer's bar: photos waiting to go, and the message
  /// being answered. They float with the composer on glass.
  Widget? _strips(BuildContext context, Widget? other) {
    final l10n = context.l10n;
    final replying = _replyTo;
    final children = <Widget>[
      ?other,
      if (_staged.isNotEmpty)
        AppComposerPhotos(
          images: <ImageProvider<Object>>[
            for (final path in _staged)
              seedMediaImage(path, width: ImageWidth.thumb),
          ],
          removeLabel: l10n.chatPhotoRemove,
          onRemove: (i) => setState(() => _staged.removeAt(i)),
        ),
      if (replying != null)
        AppComposerReplyChip(
          label: replying.mine
              ? l10n.chatReplyingToSelf
              : l10n.chatReplyingTo(
                  _thread?.memberNames[replying.author] ?? replying.author,
                ),
          detail: _quoteOf(replying).preview,
          cancelLabel: l10n.chatReplyCancel,
          onCancel: () => setState(() => _replyTo = null),
        ),
    ];
    if (children.isEmpty) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppLayoutTokens.itemGap,
      children: children,
    );
  }

  void _leave() {
    final back = widget.onBack;
    if (back != null) {
      back();
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      const MessagesRoute().go(context);
    }
  }

  Future<void> _accept() async {
    await _repo.accept(widget.id);
    await _sync();
  }

  Future<void> _decline() async {
    await _repo.decline(widget.id);
    ref
      ..invalidate(messagesUnreadCountProvider)
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider);
    if (mounted) _leave();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final thread = _thread;
    final paged = ref.watch(chatMessagesProvider(widget.id));
    final pagedError = paged.hasValue ? null : paged.error;
    final gone =
        _gone ||
        (pagedError != null &&
            (isNotFound(pagedError) || isNoAccess(pagedError)));
    final failed = _loadFailed || (pagedError != null && !gone);
    return Scaffold(
      backgroundColor: widget.ground ?? colors.bgSurface,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            _header(context, thread),
            ?widget.topCard,
            Expanded(
              child: thread != null && paged.hasValue
                  ? _body(context, thread, paged.requireValue)
                  : gone
                  ? Center(
                      child: SingleChildScrollView(
                        child: StateMessage(
                          kind: StateMessageKind.empty,
                          icon: AppIcons.lock,
                          title: l10n.chatGoneTitle,
                          body: l10n.chatGoneBody,
                          actionLabel: l10n.chatGoneAction,
                          onAction: _leave,
                        ),
                      ),
                    )
                  : failed
                  ? Center(
                      child: SingleChildScrollView(
                        child: StateMessage(
                          kind: StateMessageKind.error,
                          icon: AppIcons.alertCircle,
                          title:
                              !context.windowClass.isCompact &&
                                  _listed()?.kind == ConversationKind.request
                              ? l10n.chatLoadErrorRequestTitle
                              : l10n.chatLoadErrorTitle,
                          body: l10n.chatLoadErrorBody,
                          actionLabel: l10n.messagesErrorAction,
                          onAction: () {
                            setState(() => _loadFailed = false);
                            ref.invalidate(chatMessagesProvider(widget.id));
                            unawaited(_load());
                          },
                        ),
                      ),
                    )
                  : const SkeletonThread(),
            ),
            if (thread == null || !paged.hasValue)
              if (!gone && !failed) const SkeletonComposer(),
          ],
        ),
      ),
    );
  }

  /// The row the inbox already holds for this chat, so the header names it
  /// while the thread loads.
  ConversationSummary? _listed() {
    final rows = <ConversationSummary>[
      ...?ref.read(inboxProvider).value?.items,
      ...?ref.read(requestsProvider).value?.items,
    ];
    for (final c in rows) {
      if (c.id == widget.id) return c;
    }
    return null;
  }

  Widget _header(BuildContext context, ConversationThread? thread) {
    final l10n = context.l10n;
    final summary = thread?.summary ?? _listed();
    final group = summary?.kind == ConversationKind.group;
    final status = switch (summary?.kind) {
      ConversationKind.group =>
        thread == null || thread.members.isEmpty
            ? ''
            : l10n.chatStatusMembers(thread.members.length + 1),
      ConversationKind.request => l10n.chatStatusRequest,
      ConversationKind.order => summary?.orderLine ?? l10n.chatStatusActive,
      _ =>
        thread?.requestSent ?? false
            ? l10n.chatStatusRequestSent
            : l10n.chatStatusActive,
    };
    return AppHeader(
      style: group ? AppHeaderStyle.chatGroup : AppHeaderStyle.chat,
      onBack: widget.showBack ? _leave : null,
      backLabel: l10n.chatBackLabel,
      center: ChatHeaderIdentity(
        name: (summary?.title.isEmpty ?? true)
            ? (_listed()?.title ?? '')
            : summary!.title,
        status: summary == null ? '' : status,
        group: group,
        image: seedMediaImageOrNull(
          summary?.avatarAssets.firstOrNull,
          width: ImageWidth.avatar,
        ),
        secondImage: seedMediaImageOrNull(
          (summary?.avatarAssets.length ?? 0) > 1
              ? summary!.avatarAssets[1]
              : null,
          width: ImageWidth.avatar,
        ),
        onPressed: thread == null
            ? null
            : group
            ? (context.windowClass.isCompact
                  ? null
                  : () => unawaited(_groupInfo(context)))
            : summary!.kind != ConversationKind.direct
            ? null
            : () => unawaited(
                PublicProfileRoute(
                  username: thread.members.first,
                ).push<void>(context),
              ),
      ),
      trailing: AppIconButton(
        icon: AppIcons.more,
        size: AppIconButtonSize.l,
        style: AppIconButtonStyle.bare,
        semanticLabel: l10n.chatMoreLabel,
        onPressed: thread == null
            ? null
            : () => unawaited(_more(context, thread)),
      ),
    );
  }

  /// Group Info from medium windows up: in place of the thread in the iPad
  /// panes, a page over the thread on a medium window.
  Future<void> _groupInfo(BuildContext context) async {
    if (hasPanes(context)) {
      ref.read(openGroupInfoProvider.notifier).open(widget.id);
      return;
    }
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(builder: (_) => GroupInfoScreen(id: widget.id)),
    );
  }

  Future<void> _more(BuildContext context, ConversationThread thread) async {
    final l10n = context.l10n;
    final direct = thread.summary.kind == ConversationKind.direct;
    final choice = await showMessageActions<_ChatMore>(
      context,
      title: l10n.chatMoreLabel,
      actions: <MessageActionItem<_ChatMore>>[
        MessageActionItem<_ChatMore>(
          icon: AppIcons.flag,
          label: l10n.chatReportAction,
          value: _ChatMore.report,
          destructive: true,
        ),
        if (direct)
          MessageActionItem<_ChatMore>(
            icon: AppIcons.block,
            label: l10n.chatBlockAction,
            value: _ChatMore.block,
            destructive: true,
          ),
        MessageActionItem<_ChatMore>(
          icon: AppIcons.trash,
          label: l10n.chatMuteAction,
          value: _ChatMore.delete,
          destructive: true,
        ),
      ],
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case _ChatMore.report:
        final blocked = await showReportSheet(
          this.context,
          ReportSubject(ReportSubjectKind.conversation, widget.id),
          blockUsername: direct ? _other(thread) : null,
          blockName: direct ? thread.summary.title : null,
          blockLocation: direct ? thread.memberCities[_other(thread)] : null,
          blockImage: seedMediaImageOrNull(
            thread.summary.avatarAssets.firstOrNull,
            width: ImageWidth.avatar,
          ),
        );
        // A blocked chat disappears for the blocker, as after a direct block.
        if (blocked && mounted) _leave();
      case _ChatMore.block:
        final username = _other(thread);
        if (username == null) return;
        final blocked = await showBlockSheet(
          this.context,
          username,
          displayName: thread.summary.title,
          location: thread.memberCities[username],
          image: seedMediaImageOrNull(
            thread.summary.avatarAssets.firstOrNull,
            width: ImageWidth.avatar,
          ),
          from: ReportSubject(ReportSubjectKind.conversation, widget.id),
        );
        if (blocked && mounted) _leave();
      case _ChatMore.delete:
        await _repo.delete(widget.id);
        ref
          ..invalidate(inboxProvider)
          ..invalidate(requestsProvider)
          ..invalidate(messagesUnreadCountProvider);
        if (mounted) _leave();
    }
  }

  String? _other(ConversationThread thread) =>
      thread.members.isEmpty ? null : thread.members.first;

  Widget _body(
    BuildContext context,
    ConversationThread thread,
    PagedState<Message> paged,
  ) {
    final l10n = context.l10n;
    final now = ref.watch(clockProvider)();
    final request = thread.summary.kind == ConversationKind.request;
    final order = thread.summary.kind == ConversationKind.order;
    // An order thread holds its Order Card from the start: it is empty until
    // someone writes.
    final real = paged.items.any(
      (m) =>
          m.kind != MessageKind.system &&
          !(order && m.kind == MessageKind.orderCard),
    );
    // The loaded messages are newest first; the view draws oldest first.
    final all = <Message>[...paged.items.reversed, ..._pending];
    final notifier = _messages;
    void loadOlder() => unawaited(notifier.loadMore());
    void retryOlder() => unawaited(notifier.retry());
    final items = <ChatThreadItem>[
      for (final m in all) _item(context, thread, m),
    ];
    if (thread.requestSent) {
      items.add(
        ChatThreadItem(
          id: 'waiting',
          side: ui.MessageSide.received,
          kind: ui.MessageKind.system,
          at: now,
          text: l10n.chatRequestWaiting,
        ),
      );
    }
    final summary = thread.summary;
    final group = summary.kind == ConversationKind.group;
    // A group the viewer was removed from (Chat · No Access): the history
    // stays, a line says why, and the composer is replaced.
    if (group && !thread.canSend && !thread.requestSent) {
      items.add(
        ChatThreadItem(
          id: 'removed',
          side: ui.MessageSide.received,
          kind: ui.MessageKind.system,
          at: now,
          text: l10n.chatRemovedLine,
        ),
      );
    }
    final restricted =
        _restriction != null && !order && !request && thread.canSend;
    final attachedLook = ref.watch(attachedLookProvider)[widget.id];
    final composerState = thread.canSend && !restricted
        ? AppComposerState.empty
        : AppComposerState.disabled;
    if (request) {
      return Column(
        children: <Widget>[
          Expanded(
            child: ChatThreadView(
              items: items,
              now: now,
              controller: _controller,
              onSend: _send,
              onCamera: null,
              showCamera: false,
              todayLabel: l10n.chatToday,
              yesterdayLabel: l10n.chatYesterday,
              showComposer: false,
              showDates: false,
              older: paged,
              onLoadOlder: loadOlder,
              onRetryOlder: retryOlder,
            ),
          ),
          SafeArea(
            top: false,
            child: RequestBanner(
              title: summary.title,
              image: seedMediaImageOrNull(
                summary.avatarAssets.firstOrNull,
                width: ImageWidth.avatar,
              ),
              subtitle: l10n.chatRequestNote,
              held: l10n.chatRequestHeld,
              note: l10n.chatRequestDecline,
              acceptLabel: l10n.chatRequestAccept,
              declineLabel: l10n.chatRequestDeclineAction,
              onAccept: () => unawaited(_accept()),
              onDecline: () => unawaited(_decline()),
            ),
          ),
        ],
      );
    }
    return ChatThreadView(
      older: paged,
      onLoadOlder: loadOlder,
      onRetryOlder: retryOlder,
      items: real ? items : const <ChatThreadItem>[],
      now: now,
      controller: _controller,
      onSend: _send,
      composerFocus: _focus,
      onCamera: !thread.canSend ? null : () => unawaited(_fromCamera()),
      showCamera: thread.canSend,
      onLibrary: !thread.canSend ? null : () => unawaited(_fromLibrary()),
      hasAttachment: _staged.isNotEmpty,
      onReply: (id) {
        final m = all.where((m) => m.id == id).firstOrNull;
        if (m != null &&
            m.state != MessageState.sending &&
            m.kind != MessageKind.system &&
            m.kind != MessageKind.deleted &&
            m.kind != MessageKind.orderCard &&
            !m.id.startsWith('pending-')) {
          _replyTo_(m);
        }
      },
      onRetry: (id) => unawaited(_retry(id)),
      deliveryLabels: <ui.MessageDelivery, String>{
        ui.MessageDelivery.sending: l10n.chatSending,
        ui.MessageDelivery.sent: l10n.chatDelivered,
        ui.MessageDelivery.failed: l10n.chatNotSent,
        ui.MessageDelivery.read: l10n.chatDelivered,
      },
      onLongPress: (id) => unawaited(_longPress(context, thread, all, id)),
      composerState: composerState,
      typing: _typing,
      composerHint: l10n.chatComposerHint,
      composerDisabledHint: restricted
          ? l10n.safetyRestrictedTitle
          : group
          ? l10n.chatComposerRemoved
          : l10n.chatComposerBlocked,
      aboveComposer: restricted
          ? _restrictedStrip(context)
          : _strips(
              context,
              attachedLook == null
                  ? null
                  : AttachedLookCard(
                      postId: attachedLook,
                      removeLabel: l10n.chatAttachedRemove,
                      onRemove: () => ref
                          .read(attachedLookProvider.notifier)
                          .clear(widget.id),
                    ),
            ),
      todayLabel: l10n.chatToday,
      yesterdayLabel: l10n.chatYesterday,
      banner: _refreshFailed
          ? AppBannerRow(
              title: l10n.chatLoadFailedTitle,
              message: l10n.chatLoadFailedBody,
              icon: AppIcons.alertCircle,
              tone: BannerTone.error,
            )
          : null,
      empty: real
          ? null
          : order
          ? _OrderEmpty(
              orderId: widget.topCard == null ? thread.summary.orderId : null,
            )
          : _Intro(thread: thread),
    );
  }

  /// Messaging Restricted (449:10140): the banner row with the date and Ask
  /// for Review, on a glass strip over the disabled composer.
  Widget _restrictedStrip(BuildContext context) {
    final l10n = context.l10n;
    final until = DateFormat(
      'd MMM',
      Localizations.localeOf(context).toString(),
    ).format(_restriction!.until);
    final ask = Button(
      label: l10n.safetyRestrictedAsk,
      kind: ButtonKind.secondary,
      expand: true,
      onPressed: _reviewAsked ? null : () => unawaited(_askForReview()),
    );
    return AppComposerStrip(
      padding: const EdgeInsets.symmetric(vertical: AppLayoutTokens.itemGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppLayoutTokens.itemGap,
        children: <Widget>[
          AppBannerRow(
            title: l10n.safetyRestrictedTitle,
            message: l10n.safetyRestrictedBody(until),
            icon: AppIcons.alertCircle,
            tone: BannerTone.warn,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: context.windowClass.isCompact
                ? ask
                // On an iPad the button keeps a phone's width (C84).
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kChatButtonMax,
                      ),
                      child: ask,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  ChatThreadItem _item(
    BuildContext context,
    ConversationThread thread,
    Message m,
  ) {
    final l10n = context.l10n;
    final kind = switch (m.kind) {
      MessageKind.text => ui.MessageKind.text,
      MessageKind.photo => ui.MessageKind.photo,
      MessageKind.sharedLook => ui.MessageKind.sharedLook,
      MessageKind.storyReply => ui.MessageKind.storyReply,
      MessageKind.orderCard => ui.MessageKind.orderCard,
      MessageKind.deleted => ui.MessageKind.deleted,
      MessageKind.system => ui.MessageKind.system,
    };
    final refId = m.refId;
    return ChatThreadItem(
      id: m.id,
      side: m.mine ? ui.MessageSide.sent : ui.MessageSide.received,
      kind: kind,
      at: m.at,
      text: m.kind == MessageKind.deleted ? l10n.chatDeletedMessage : m.text,
      delivery: switch (m.state) {
        MessageState.sending => ui.MessageDelivery.sending,
        MessageState.sent => ui.MessageDelivery.sent,
        MessageState.failed => ui.MessageDelivery.failed,
        MessageState.read => ui.MessageDelivery.read,
      },
      card: switch (m.kind) {
        MessageKind.sharedLook when refId != null => SharedLookMessageCard(
          postId: refId,
        ),
        MessageKind.orderCard when refId != null => OrderMessageCard(
          orderId: refId,
        ),
        _ => null,
      },
      storyImage: m.kind == MessageKind.storyReply && refId != null
          ? seedMediaImageOrNull(
              ref
                  .watch(
                    storyReplyStillProvider((
                      itemId: refId,
                      // A sent reply answers the other member's story.
                      author: m.mine ? thread.members.firstOrNull ?? '' : null,
                    )),
                  )
                  .value,
              width: ImageWidth.tile,
            )
          : null,
      authorName: thread.memberNames[m.author] ?? m.author,
      authorImage: seedMediaImageOrNull(
        thread.memberAvatars[m.author],
        width: ImageWidth.avatar,
      ),
      reaction: m.reaction,
      photos: <ImageProvider<Object>>[
        for (final p in m.photos) seedMediaImage(p, width: ImageWidth.screen),
      ],
      quote: m.quote == null
          ? null
          : ui.BubbleQuote(
              author: m.quote!.author,
              text: m.quote!.preview,
              deleted: m.quote!.deleted,
            ),
      quoteId: m.quote?.id,
    );
  }

  Future<void> _longPress(
    BuildContext context,
    ConversationThread thread,
    List<Message> all,
    String id,
  ) async {
    final message = all.firstWhere((m) => m.id == id);
    if (message.state == MessageState.sending ||
        message.kind == MessageKind.system ||
        message.kind == MessageKind.deleted) {
      return;
    }
    final l10n = context.l10n;
    final index = all.indexWhere((m) => m.id == id);
    final result = await showMessageActionsOverlay(
      context,
      message: _item(context, thread, message),
      mine: message.mine,
      canCopy: message.text != null,
      chatActions: thread.summary.kind != ConversationKind.order,
      following: <ChatThreadItem>[
        for (final m in all.skip(index + 1))
          if (m.kind != MessageKind.system) _item(context, thread, m),
      ],
    );
    if (!mounted || result == null) return;
    switch (result.action) {
      case MessageAction.react:
        final emoji = result.emoji ?? '';
        await _applyToMessage(
          message.id,
          (m) => emoji.isEmpty
              ? m.copyWith(clearReaction: true)
              : m.copyWith(reaction: emoji),
          () => _repo.react(widget.id, message.id, emoji),
        );
      case MessageAction.reply:
        _replyTo_(message);
      case MessageAction.copy:
        await Clipboard.setData(ClipboardData(text: message.text ?? ''));
        if (!mounted) return;
        showAppToast(this.context, l10n.chatCopied, kind: ToastKind.success);
      case MessageAction.report:
        final direct = thread.summary.kind == ConversationKind.direct;
        final other = direct && !message.mine ? _other(thread) : null;
        final blocked = await showReportSheet(
          this.context,
          ReportSubject(ReportSubjectKind.message, message.id),
          blockUsername: other,
          blockName: other == null ? null : thread.summary.title,
          blockLocation: other == null ? null : thread.memberCities[other],
          blockImage: seedMediaImageOrNull(
            thread.summary.avatarAssets.firstOrNull,
            width: ImageWidth.avatar,
          ),
        );
        if (blocked && mounted) _leave();
      case MessageAction.delete:
        await _applyToMessage(
          message.id,
          (m) => m.copyWith(kind: MessageKind.deleted),
          () => _repo.deleteMessage(widget.id, message.id),
        );
    }
  }
}

enum _ChatMore { report, block, delete }

/// The intro of a chat with no messages yet: the person, a View Profile
/// button and a line asking to say hello.
class _Intro extends StatelessWidget {
  const _Intro({required this.thread});

  final ConversationThread thread;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final summary = thread.summary;
    final username = thread.members.isEmpty ? '' : thread.members.first;
    final city = thread.memberCities[username] ?? '';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Avatar(
              name: summary.title,
              size: AvatarSize.s96,
              image: seedMediaImageOrNull(
                summary.avatarAssets.firstOrNull,
                width: ImageWidth.avatar,
              ),
            ),
            const SizedBox(height: AppLayoutTokens.itemGap),
            UserText(
              summary.title,
              style: type.heading.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AppSpaceTokens.s4),
            UserText(
              city.isEmpty
                  ? '@$username'
                  : l10n.chatIntroHandle(username, city),
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
            const SizedBox(height: AppLayoutTokens.blockGap),
            SizedBox(
              width: 280,
              child: Button(
                label: l10n.chatIntroAction,
                kind: ButtonKind.secondary,
                expand: true,
                onPressed: username.isEmpty
                    ? null
                    : () => unawaited(
                        PublicProfileRoute(
                          username: username,
                        ).push<void>(context),
                      ),
              ),
            ),
            const SizedBox(height: AppLayoutTokens.blockGap),
            Text(
              l10n.chatIntroTitle,
              style: type.bodyStrong.copyWith(color: colors.textPrimary),
            ),
            const SizedBox(height: AppSpaceTokens.s8),
            Text(
              l10n.chatIntroBody,
              textAlign: TextAlign.center,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// An order thread with no messages: its Order Card, then the Figma
/// `Order Thread` empty state under it.
class _OrderEmpty extends StatelessWidget {
  const _OrderEmpty({required this.orderId});

  final String? orderId;

  @override
  Widget build(BuildContext context) {
    final id = orderId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (id != null)
          Padding(
            padding: const EdgeInsets.all(AppLayoutTokens.pageMargin),
            child: OrderMessageCard(orderId: id),
          ),
        const EmptyState(kind: EmptyStateKind.orderThread),
      ],
    );
  }
}

/// The widest a chat's own button gets on an iPad: a phone's full-width
/// button.
const double kChatButtonMax = 400;
