import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chat_thread_view.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/message_bubble.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:cupertino_native_better/cupertino_native_better.dart'
    show CNTabBarRouteObserver;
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
  List<ChatThreadItem> following = const <ChatThreadItem>[],
}) {
  final l10n = context.l10n;
  CNTabBarRouteObserver.markAnyModalActive();
  return Navigator.of(context, rootNavigator: true)
      .push<MessageActionResult>(
        PageRouteBuilder<MessageActionResult>(
          opaque: false,
          barrierDismissible: true,
          barrierColor: kModalDim,
          barrierLabel: l10n.chatActionsTitle,
          transitionDuration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          reverseTransitionDuration: context.reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 140),
          pageBuilder: (context, animation, secondary) => FadeTransition(
            opacity: animation,
            child: _Overlay(
              message: message,
              mine: mine,
              canCopy: canCopy,
              following: following,
            ),
          ),
        ),
      )
      .whenComplete(CNTabBarRouteObserver.markAnyModalInactive);
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.message,
    required this.mine,
    required this.canCopy,
    required this.following,
  });

  final ChatThreadItem message;
  final bool mine;
  final bool canCopy;
  final List<ChatThreadItem> following;

  Widget _bubble(ChatThreadItem item, bool sent) => MessageBubble(
    side: sent ? MessageSide.sent : MessageSide.received,
    kind: item.kind,
    text: item.text,
    card: item.card,
    storyImage: item.storyImage,
    showAvatar: !sent,
    avatarName: item.authorName,
    avatarImage: item.authorImage,
    reaction: item.reaction,
    deliveryLabels: const <MessageDelivery, String>{
      MessageDelivery.sent: 'Sent',
    },
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final top = MediaQuery.paddingOf(context).top;
    void pop(MessageActionResult result) => Navigator.of(context).pop(result);
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            right: 0,
            top: top + 56,
            bottom: 0,
            child: ColoredBox(color: context.appColors.bgSurface),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: top + 166,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _bubble(message, mine),
                ),
                for (final item in following.take(1))
                  _bubble(item, item.side == MessageSide.sent),
              ],
            ),
          ),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: ColoredBox(
                color: context.appColors.overlayScrim.withValues(alpha: 0.5),
              ),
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
            child: _bubble(message, mine),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _ActionsSheet(
              title: l10n.chatActionsTitle,
              children: <Widget>[
                MenuItem(
                  dense: true,
                  icon: AppIcons.comment,
                  label: l10n.chatActionReply,
                  onPressed: () =>
                      pop(const MessageActionResult(MessageAction.reply)),
                ),
                if (canCopy)
                  MenuItem(
                    dense: true,
                    icon: AppIcons.link,
                    label: l10n.chatActionCopy,
                    onPressed: () =>
                        pop(const MessageActionResult(MessageAction.copy)),
                  ),
                if (mine)
                  MenuItem(
                    dense: true,
                    icon: AppIcons.close,
                    label: l10n.chatActionDelete,
                    kind: MenuItemKind.destructive,
                    onPressed: () =>
                        pop(const MessageActionResult(MessageAction.delete)),
                  )
                else
                  MenuItem(
                    dense: true,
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
    useRootNavigator: true,
    backgroundColor: Colors.transparent,
    barrierColor: kModalDim,
    builder: (sheet) => _ActionsSheet(
      title: title,
      children: <Widget>[
        for (final action in actions)
          MenuItem(
            dense: true,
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
    final radius = BorderRadius.vertical(
      top: Radius.circular(context.appRadii.xl),
    );
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface.withValues(alpha: 0.94),
            border: Border(top: BorderSide(color: colors.lineHairline)),
            borderRadius: radius,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                height: 28,
                child: Center(
                  child: Container(
                    width: 36,
                    height: 5,
                    decoration: BoxDecoration(
                      color: colors.lineStrong,
                      borderRadius: BorderRadius.circular(
                        context.appRadii.full,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s8,
                ),
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: context.appType.heading.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
              ...children,
              SizedBox(
                height: math.max(
                  AppSpaceTokens.s24,
                  MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
