import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/chat_composer.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/typing_bubble.dart';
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
  });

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
class ChatThreadView extends StatelessWidget {
  const ChatThreadView({
    required this.items,
    required this.now,
    required this.controller,
    required this.onSend,
    required this.onCamera,
    this.showCamera = true,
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

  String _day(DateTime at) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return todayLabel;
    if (diff == 1) return yesterdayLabel;
    return formatMonthDay(at);
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final previous = i == 0 ? null : items[i - 1];
      final next = i == items.length - 1 ? null : items[i + 1];
      if (showDates &&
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
        MessageBubble(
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
          deliveryLabels: deliveryLabels ?? MessageBubble.defaultDeliveryLabels,
          onLongPress: onLongPress == null ? null : () => onLongPress!(item.id),
          onRetry: onRetry == null ? null : () => onRetry!(item.id),
        ),
      );
    }
    if (typing) {
      rows.add(
        const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16 + 32,
            vertical: AppSpaceTokens.s4,
          ),
          child: Align(alignment: Alignment.centerLeft, child: TypingBubble()),
        ),
      );
    }
    return Column(
      children: <Widget>[
        ?banner,
        Expanded(
          child: items.isEmpty && empty != null
              ? empty!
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
        ?aboveComposer,
        if (showComposer)
          ChatComposer(
            controller: controller,
            onSend: onSend,
            onCamera: onCamera,
            showCamera: showCamera,
            state: composerState,
            focusNode: composerFocus,
            hint: composerHint,
            disabledHint: composerDisabledHint,
            platform: platform,
            ground: ground,
          ),
      ],
    );
  }
}
