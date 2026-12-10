import 'dart:async' show unawaited;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/chat_composer.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/photo_viewer.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:material_ui/material_ui.dart';

/// One message of a thread as the view draws it: plain values, so a
/// direct chat, a group chat and an order thread share one view.
@immutable
class ChatThreadItem {
  const ChatThreadItem({
    required this.id,
    required this.side,
    required this.kind,
    required this.at,
    this.text,
    this.delivery = MessageDelivery.sent,
    this.card,
    this.storyImage,
    this.authorName,
    this.authorImage,
    this.reaction,
    this.photos = const <ImageProvider<Object>>[],
    this.quote,
    this.quoteId,
  });

  /// A photo message's pictures in order.
  final List<ImageProvider<Object>> photos;

  /// The message this one replies to and its id (the thread scrolls to it).
  final BubbleQuote? quote;
  final String? quoteId;

  final String id;

  /// The quick reaction the viewer left on this message.
  final String? reaction;
  final MessageSide side;
  final MessageKind kind;
  final DateTime at;
  final String? text;
  final MessageDelivery delivery;
  final Widget? card;
  final ImageProvider<Object>? storyImage;
  final String? authorName;
  final ImageProvider<Object>? authorImage;
}

/// ChatThreadView — the message list and composer shared by the Chat and
/// Order Thread screens. Oldest first in [items]; the view draws newest at
/// the bottom, a Date Divider per day, the avatar on the last received
/// bubble of a run, the typing bubble while [typing], and the composer.
/// Sending is optimistic at the owner: it adds an item with
/// [MessageDelivery.sending], then moves it to sent or failed; Retry calls
/// [onRetry]. [now] pins "Today" and "Yesterday".
class ChatThreadView extends StatefulWidget {
  const ChatThreadView({
    required this.items,
    required this.now,
    required this.controller,
    required this.onSend,
    required this.onCamera,
    this.showCamera = true,
    this.onLibrary,
    this.hasAttachment = false,
    this.onReply,
    this.onRetry,
    this.typing = false,
    this.composerState = ChatComposerState.empty,
    this.banner,
    this.aboveComposer,
    this.onLongPress,
    this.deliveryLabels,
    this.composerHint = 'Message',
    this.composerDisabledHint = 'You can’t message this account',
    this.showComposer = true,
    this.showDates = true,
    this.composerFocus,
    this.empty,
    this.todayLabel = 'Today',
    this.yesterdayLabel = 'Yesterday',
    this.platform,
    this.ground,
    super.key,
  });

  /// The page ground behind the composer when it is not the Surface.
  final Color? ground;
  final List<ChatThreadItem> items;
  final DateTime now;
  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback? onCamera;
  final bool showCamera;

  /// The photo-library button beside the camera; off when null.
  final VoidCallback? onLibrary;

  /// Photos waiting to be sent: the send button shows without text.
  final bool hasAttachment;

  /// A swipe on a message asks to reply to it, by its id.
  final ValueChanged<String>? onReply;
  final ValueChanged<String>? onRetry;
  final bool typing;
  final ChatComposerState composerState;

  /// A strip over the list, such as a Request Banner.
  final Widget? banner;

  /// A strip between the list and the composer, such as Messaging Restricted.
  final Widget? aboveComposer;

  /// Long press on a message, by its id.
  final ValueChanged<String>? onLongPress;

  /// Delivery wording under sent bubbles; the part's English when null.
  final Map<MessageDelivery, String>? deliveryLabels;
  final String composerHint;
  final String composerDisabledHint;

  /// False draws no composer (a request waiting to be accepted).
  final bool showComposer;

  /// False draws no date dividers (the one message of a request).
  final bool showDates;
  final FocusNode? composerFocus;

  /// Drawn in place of the list when there are no items.
  final Widget? empty;
  final String todayLabel;
  final String yesterdayLabel;
  final AppPlatform? platform;

  @override
  State<ChatThreadView> createState() => _ChatThreadViewState();
}

class _ChatThreadViewState extends State<ChatThreadView> {
  final Map<String, GlobalKey> _keys = <String, GlobalKey>{};

  GlobalKey _keyOf(String id) => _keys.putIfAbsent(id, GlobalKey.new);

  /// Brings the message [id] to the middle of the list.
  void _scrollTo(String id) {
    final target = _keys[id]?.currentContext;
    if (target == null) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignment: 0.4,
        duration: context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  String _day(DateTime at) {
    final now = widget.now;
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return widget.todayLabel;
    if (diff == 1) return widget.yesterdayLabel;
    return formatMonthDay(at);
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < widget.items.length; i++) {
      final item = widget.items[i];
      final previous = i == 0 ? null : widget.items[i - 1];
      final next = i == widget.items.length - 1 ? null : widget.items[i + 1];
      if (widget.showDates &&
          (previous == null ||
              previous.at.year != item.at.year ||
              previous.at.month != item.at.month ||
              previous.at.day != item.at.day)) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(
              top: AppSpaceTokens.s8,
              bottom: AppSpaceTokens.s4,
            ),
            child: DateDivider(label: _day(item.at)),
          ),
        );
      }
      final lastOfRun =
          item.side == MessageSide.received &&
          (next == null || next.side != MessageSide.received);
      rows.add(
        KeyedSubtree(
          key: _keyOf(item.id),
          child: MessageBubble(
            key: ValueKey<String>(item.id),
            side: item.side,
            kind: item.kind,
            text: item.text,
            delivery: item.delivery,
            card: item.card,
            storyImage: item.storyImage,
            showAvatar: lastOfRun,
            avatarName: item.authorName,
            avatarImage: item.authorImage,
            reaction: item.reaction,
            photos: item.photos,
            onPhotoTap: item.photos.isEmpty
                ? null
                : (i) => unawaited(
                    showPhotoViewer(context, photos: item.photos, initial: i),
                  ),
            quote: item.quote == null
                ? null
                : BubbleQuote(
                    author: item.quote!.author,
                    text: item.quote!.text,
                    deleted: item.quote!.deleted,
                    onTap: item.quoteId == null
                        ? null
                        : () => _scrollTo(item.quoteId!),
                  ),
            onReply: widget.onReply == null
                ? null
                : () => widget.onReply!(item.id),
            deliveryLabels:
                widget.deliveryLabels ?? MessageBubble.defaultDeliveryLabels,
            onLongPress: widget.onLongPress == null
                ? null
                : () => widget.onLongPress!(item.id),
            onRetry: widget.onRetry == null
                ? null
                : () => widget.onRetry!(item.id),
          ),
        ),
      );
    }
    if (widget.typing) {
      rows.add(
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16 + AppSpaceTokens.s32,
            vertical: AppSpaceTokens.s4,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TypingBubble(),
          ),
        ),
      );
    }
    return Column(
      children: <Widget>[
        ?widget.banner,
        Expanded(
          child: widget.items.isEmpty && widget.empty != null
              ? widget.empty!
              : LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    reverse: true,
                    padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: box.maxHeight - AppSpaceTokens.s8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: AppSpaceTokens.s4,
                        children: rows,
                      ),
                    ),
                  ),
                ),
        ),
        ?widget.aboveComposer,
        if (widget.showComposer)
          ChatComposer(
            controller: widget.controller,
            onSend: widget.onSend,
            onCamera: widget.onCamera,
            showCamera: widget.showCamera,
            onLibrary: widget.onLibrary,
            hasAttachment: widget.hasAttachment,
            state: widget.composerState,
            focusNode: widget.composerFocus,
            hint: widget.composerHint,
            disabledHint: widget.composerDisabledHint,
            platform: widget.platform,
            ground: widget.ground,
          ),
      ],
    );
  }
}
