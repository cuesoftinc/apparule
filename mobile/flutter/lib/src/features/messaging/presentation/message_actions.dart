import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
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
  bool chatActions = true,
  List<ChatThreadItem> following = const <ChatThreadItem>[],
}) {
  final l10n = context.l10n;
  // From medium windows up the overlay is drawn on the window-wide host over
  // the chat's own area, so its dim covers the rail and the list too.
  if (!context.windowClass.isCompact) {
    final box = context.findRenderObject();
    final host = ModalHost.contextFor(context);
    if (box is RenderBox && box.hasSize && host != context) {
      final area = box.localToGlobal(Offset.zero) & box.size;
      CNTabBarRouteObserver.markAnyModalActive();
      return showGeneralDialog<MessageActionResult>(
        context: host,
        barrierDismissible: true,
        barrierLabel: l10n.chatActionsTitle,
        barrierColor: kModalDim,
        transitionDuration: context.reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 180),
        transitionBuilder: (context, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
        pageBuilder: (context, animation, secondaryAnimation) => _AreaOverlay(
          area: area,
          message: message,
          mine: mine,
          canCopy: canCopy,
          chatActions: chatActions,
          following: following,
        ),
      ).whenComplete(CNTabBarRouteObserver.markAnyModalInactive);
    }
  }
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
              chatActions: chatActions,
              following: following,
            ),
          ),
        ),
      )
      .whenComplete(CNTabBarRouteObserver.markAnyModalInactive);
}

Widget _overlayBubble(BuildContext context, ChatThreadItem item, bool sent) =>
    MessageBubble(
      side: sent ? MessageSide.sent : MessageSide.received,
      kind: item.kind,
      text: item.text,
      card: item.card,
      storyImage: item.storyImage,
      showAvatar: !sent,
      avatarName: item.authorName,
      avatarImage: item.authorImage,
      reaction: item.reaction,
      photos: item.photos,
      quote: item.quote,
      deliveryLabels: <MessageDelivery, String>{
        MessageDelivery.sent: context.l10n.chatDelivered,
      },
    );

/// The Reply, Copy and Report (or Delete for Everyone) rows of the Message
/// menu.
List<Widget> _messageMenuItems(
  BuildContext context, {
  required bool mine,
  required bool canCopy,
  required bool chatActions,
  required void Function(MessageActionResult) pop,
}) {
  final l10n = context.l10n;
  return <Widget>[
    MenuItem(
      dense: true,
      icon: AppIcons.comment,
      label: l10n.chatActionReply,
      onPressed: () => pop(const MessageActionResult(MessageAction.reply)),
    ),
    if (canCopy)
      MenuItem(
        dense: true,
        icon: AppIcons.link,
        label: l10n.chatActionCopy,
        onPressed: () => pop(const MessageActionResult(MessageAction.copy)),
      ),
    if (!chatActions)
      ...<Widget>[]
    else if (mine)
      MenuItem(
        dense: true,
        icon: AppIcons.close,
        label: l10n.chatActionDelete,
        kind: MenuItemKind.destructive,
        onPressed: () => pop(const MessageActionResult(MessageAction.delete)),
      )
    else
      MenuItem(
        dense: true,
        icon: AppIcons.flag,
        label: l10n.chatActionReport,
        kind: MenuItemKind.destructive,
        onPressed: () => pop(const MessageActionResult(MessageAction.report)),
      ),
  ];
}

class _Overlay extends StatelessWidget {
  const _Overlay({
    required this.message,
    required this.mine,
    required this.canCopy,
    required this.chatActions,
    required this.following,
  });

  final ChatThreadItem message;
  final bool mine;
  final bool canCopy;
  final bool chatActions;
  final List<ChatThreadItem> following;

  Widget _bubble(BuildContext context, ChatThreadItem item, bool sent) =>
      _overlayBubble(context, item, sent);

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
                  child: _bubble(context, message, mine),
                ),
                for (final item in following.take(1))
                  _bubble(context, item, item.side == MessageSide.sent),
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
          if (chatActions)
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
            child: _bubble(context, message, mine),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _ActionsSheet(
              title: l10n.chatActionsTitle,
              children: _messageMenuItems(
                context,
                mine: mine,
                canCopy: canCopy,
                chatActions: chatActions,
                pop: pop,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The Message Actions overlay of medium and expanded windows (Figma
/// `Message Actions`): the window dims, the quick reactions sit above the
/// chosen message inside the chat's own [area], and the Message menu is a
/// centred 340 card with every corner round, under the shown messages and
/// never above the window's middle.
class _AreaOverlay extends StatefulWidget {
  const _AreaOverlay({
    required this.area,
    required this.message,
    required this.mine,
    required this.canCopy,
    required this.chatActions,
    required this.following,
  });

  final Rect area;
  final ChatThreadItem message;
  final bool mine;
  final bool canCopy;
  final bool chatActions;
  final List<ChatThreadItem> following;

  @override
  State<_AreaOverlay> createState() => _AreaOverlayState();
}

class _AreaOverlayState extends State<_AreaOverlay> {
  final GlobalKey _shown = GlobalKey();
  final GlobalKey _card = GlobalKey();
  double? _cardTop;

  static const double _cardWidth = 340;
  static const double _bubblesFromTop = 168;
  static const double _reactionsFromTop = 116;
  static const double _reactionsWidth = 8 * 44;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _place());
  }

  void _place() {
    if (!mounted) return;
    final shown = _shown.currentContext?.size;
    final card = _card.currentContext?.size;
    if (shown == null || card == null) return;
    final window = MediaQuery.sizeOf(context);
    final bubblesTop =
        widget.area.top + MediaQuery.paddingOf(context).top + _bubblesFromTop;
    final below = bubblesTop + shown.height + AppSpaceTokens.s24;
    final centred = (window.height - card.height) / 2;
    setState(() => _cardTop = math.max(centred, below));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final area = widget.area;
    final top = area.top + MediaQuery.paddingOf(context).top;
    void pop(MessageActionResult result) => Navigator.of(context).pop(result);
    final reactionsWidth = math.min(
      area.width - 2 * AppSpaceTokens.s16,
      _reactionsWidth,
    );
    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: <Widget>[
          PositionedDirectional(
            start: area.left,
            width: area.width,
            top: top + 56,
            bottom: 0,
            child: ColoredBox(color: colors.bgSurface),
          ),
          PositionedDirectional(
            start: area.left,
            width: area.width,
            top: top + _bubblesFromTop,
            child: Column(
              key: _shown,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: _overlayBubble(context, widget.message, widget.mine),
                ),
                for (final item in widget.following.take(1))
                  _overlayBubble(context, item, item.side == MessageSide.sent),
              ],
            ),
          ),
          PositionedDirectional(
            start: area.left,
            width: area.width,
            top: area.top,
            height: area.height,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: const ColoredBox(color: kModalDim),
            ),
          ),
          if (widget.chatActions)
            PositionedDirectional(
              start: area.left + AppSpaceTokens.s16,
              width: reactionsWidth,
              top: top + _reactionsFromTop,
              child: QuickReactions(
                reactions: messageReactions,
                onReact: (emoji) =>
                    pop(MessageActionResult(MessageAction.react, emoji)),
              ),
            ),
          PositionedDirectional(
            start: area.left,
            width: area.width,
            top: top + _bubblesFromTop,
            child: _overlayBubble(context, widget.message, widget.mine),
          ),
          PositionedDirectional(
            start: area.center.dx - _cardWidth / 2,
            width: _cardWidth,
            top: _cardTop ?? 0,
            child: Opacity(
              opacity: _cardTop == null ? 0 : 1,
              child: _ActionsCard(
                key: _card,
                title: l10n.chatActionsTitle,
                children: _messageMenuItems(
                  context,
                  mine: widget.mine,
                  canCopy: widget.canCopy,
                  chatActions: widget.chatActions,
                  pop: pop,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The centred Message menu card of the iPad frames: the title on a 39 high
/// head, the rows under it, every corner round, the glass of the actions
/// sheet.
class _ActionsCard extends StatelessWidget {
  const _ActionsCard({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.xl);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface.withValues(alpha: 0.94),
            borderRadius: radius,
            border: Border.all(color: colors.lineHairline),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                height: 39,
                child: Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpaceTokens.s8,
                    left: AppSpaceTokens.s16,
                    right: AppSpaceTokens.s16,
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: context.appType.heading.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

/// A plain bottom sheet of actions (the chat More menu), the centred card on
/// medium and expanded windows.
Future<T?> showMessageActions<T>(
  BuildContext context, {
  required String title,
  required List<MessageActionItem<T>> actions,
}) {
  if (!context.windowClass.isCompact) {
    return showGeneralDialog<T>(
      context: ModalHost.contextFor(context),
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: kModalDim,
      transitionBuilder: (context, animation, secondaryAnimation, child) =>
          FadeTransition(opacity: animation, child: child),
      pageBuilder: (sheet, animation, secondaryAnimation) => Material(
        type: MaterialType.transparency,
        child: Center(
          child: SizedBox(
            width: 340,
            child: _ActionsCard(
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
          ),
        ),
      ),
    );
  }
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
