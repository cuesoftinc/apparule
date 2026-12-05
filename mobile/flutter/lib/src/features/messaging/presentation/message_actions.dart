import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chat_thread_view.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// What the viewer chose in the message actions overlay.
enum MessageAction { react, reply, copy, report, delete }

/// The choice and, for a reaction, the emoji.
class MessageActionResult {
  const MessageActionResult(this.action, [this.emoji]);

  final MessageAction action;
  final String? emoji;
}

/// The Figma `Quick Reactions` row of the Message Actions frames.
const List<String> messageReactions = <String>[
  '❤️',
  '😂',
  '😮',
  '😍',
  '👏',
  '🔥',
  '😢',
  '🙌',
];

/// One row of a plain actions sheet.
class MessageActionItem<T> {
  const MessageActionItem({
    required this.icon,
    required this.label,
    required this.value,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final T value;
  final bool destructive;
}

/// The Message Actions frames: the chat dims, the quick reactions sit above
/// the chosen message, which is lifted out of the list, and the Message
/// sheet (Reply, Copy, Report, or Delete for Everyone on your own message)
/// rises from the bottom.
Future<MessageActionResult?> showMessageActionsOverlay(
  BuildContext context, {
  required ChatThreadItem message,
  required bool mine,
  required bool canCopy,
}) {
  final l10n = context.l10n;
  return Navigator.of(context).push<MessageActionResult>(
    PageRouteBuilder<MessageActionResult>(
      opaque: false,
      barrierDismissible: true,
      barrierColor: context.appColors.overlayScrim.withValues(alpha: 0.5),
      barrierLabel: l10n.chatActionsTitle,
      transitionDuration: context.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      reverseTransitionDuration: context.reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 140),
      pageBuilder: (context, animation, secondary) => FadeTransition(
        opacity: animation,
        child: _Overlay(message: message, mine: mine, canCopy: canCopy),
      ),
    ),
  );
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.message,
    required this.mine,
    required this.canCopy,
  });

  final ChatThreadItem message;
  final bool mine;
  final bool canCopy;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final top = MediaQuery.paddingOf(context).top;
    void pop(MessageActionResult result) => Navigator.of(context).pop(result);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
          Positioned(
            left: AppSpaceTokens.s16,
            right: AppSpaceTokens.s16,
            top: top + 114,
            child: QuickReactions(
              reactions: messageReactions,
              onReact: (emoji) =>
                  pop(MessageActionResult(MessageAction.react, emoji)),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: top + 166,
            child: MessageBubble(
              side: mine ? MessageSide.sent : MessageSide.received,
              kind: message.kind,
              text: message.text,
              card: message.card,
              storyImage: message.storyImage,
              showAvatar: !mine,
              avatarName: message.authorName,
              avatarImage: message.authorImage,
              deliveryLabels: const <MessageDelivery, String>{},
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _ActionsSheet(
              title: l10n.chatActionsTitle,
              children: <Widget>[
                MenuItem(
                  icon: AppIcons.comment,
                  label: l10n.chatActionReply,
                  onPressed: () =>
                      pop(const MessageActionResult(MessageAction.reply)),
                ),
                if (canCopy)
                  MenuItem(
                    icon: AppIcons.link,
                    label: l10n.chatActionCopy,
                    onPressed: () =>
                        pop(const MessageActionResult(MessageAction.copy)),
                  ),
                if (mine)
                  MenuItem(
                    icon: AppIcons.close,
                    label: l10n.chatActionDelete,
                    kind: MenuItemKind.destructive,
                    onPressed: () =>
                        pop(const MessageActionResult(MessageAction.delete)),
                  )
                else
                  MenuItem(
                    icon: AppIcons.flag,
                    label: l10n.chatActionReport,
                    kind: MenuItemKind.destructive,
                    onPressed: () =>
                        pop(const MessageActionResult(MessageAction.report)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A plain bottom sheet of actions (the chat More menu).
Future<T?> showMessageActions<T>(
  BuildContext context, {
  required String title,
  required List<MessageActionItem<T>> actions,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    barrierColor: context.appColors.overlayScrim.withValues(alpha: 0.5),
    builder: (sheet) => _ActionsSheet(
      title: title,
      children: <Widget>[
        for (final action in actions)
          MenuItem(
            icon: action.icon,
            label: action.label,
            kind: action.destructive
                ? MenuItemKind.destructive
                : MenuItemKind.defaultKind,
            onPressed: () => Navigator.of(sheet).pop(action.value),
          ),
      ],
    ),
  );
}

class _ActionsSheet extends StatelessWidget {
  const _ActionsSheet({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.appRadii.xxl),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colors.lineStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
              child: Text(
                title,
                style: context.appType.heading.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            ...children,
            const SizedBox(height: AppSpaceTokens.s8),
          ],
        ),
      ),
    );
  }
}
