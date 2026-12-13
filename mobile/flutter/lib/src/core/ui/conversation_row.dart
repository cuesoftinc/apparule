import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Conversation Row` Kind axis (278:2451).
enum ConversationKind { direct, group, order, request }

/// ConversationRow — the Figma `Conversation Row` set (278:2451): a 72 px
/// inbox row. Direct shows one avatar, Group two overlapped, Order the
/// look with a bag mark and an "Order" tag (the thread stays in the
/// order), Request a direct row in the Requests folder. Unread shows the
/// violet dot and the bold preview. The time arrives formatted.
class ConversationRow extends StatelessWidget {
  const ConversationRow({
    required this.kind,
    required this.name,
    required this.preview,
    required this.time,
    required this.onPressed,
    this.image,
    this.secondImage,
    this.unread = false,
    this.orderTag,
    this.requestTag,
    this.onLongPress,
    this.selected = false,
    super.key,
  });

  final ConversationKind kind;
  final String name;
  final String preview;
  final String time;
  final ImageProvider<Object>? image;

  /// The second member avatar of a group.
  final ImageProvider<Object>? secondImage;
  final bool unread;
  final String? orderTag;
  final String? requestTag;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;

  /// The row whose thread is open in the detail pane (iPad panes).
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      onLongPress: onLongPress,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: unread
          ? context.l10n.uiBConversationUnread(name, preview, time)
          : context.l10n.uiBConversation(name, preview, time),
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? colors.bgGround : null,
          borderRadius: BorderRadius.circular(context.appRadii.md),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
              vertical: AppSpaceTokens.s12,
            ),
            child: Row(
              children: <Widget>[
                _lead(context),
                const SizedBox(width: AppSpaceTokens.s16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Row(
                              children: <Widget>[
                                Flexible(
                                  child: UserText(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: type.bodyStrong.copyWith(
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                                if (kind == ConversationKind.order ||
                                    kind ==
                                        ConversationKind.request) ...<Widget>[
                                  const SizedBox(width: AppSpaceTokens.s6),
                                  Text(
                                    kind == ConversationKind.order
                                        ? (orderTag ??
                                              context.l10n.messagesOrderTag)
                                        : (requestTag ??
                                              context.l10n.messagesRequestTag),
                                    style: type.caption.copyWith(
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          // The unread dot ends the name line, so the time
                          // under it ends at the page margin.
                          if (unread) ...<Widget>[
                            const SizedBox(width: AppSpaceTokens.s8),
                            SizedBox.square(
                              dimension: 8,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.accentDefault,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: UserText(
                              preview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: (unread ? type.bodyStrong : type.body)
                                  .copyWith(
                                    color: unread
                                        ? colors.textPrimary
                                        : colors.textSecondary,
                                  ),
                            ),
                          ),
                          const SizedBox(width: AppSpaceTokens.s6),
                          Text(
                            time,
                            style: type.caption.copyWith(
                              color: unread
                                  ? colors.textPrimary
                                  : colors.textSecondary,
                              fontWeight: unread ? FontWeight.w600 : null,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _lead(BuildContext context) {
    final colors = context.appColors;
    switch (kind) {
      case ConversationKind.order:
        return SizedBox.square(
          dimension: 56,
          child: Stack(
            children: <Widget>[
              AppPhoto(
                image: image,
                width: 56,
                height: 56,
                radius: context.appRadii.full,
              ),
              PositionedDirectional(
                start: 34,
                top: 34,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: colors.accentDefault,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.bgSurface, width: 2),
                  ),
                  child: Icon(
                    AppIcons.bag,
                    size: AppIconTokens.micro,
                    color: colors.textOnAccent,
                  ),
                ),
              ),
            ],
          ),
        );
      case ConversationKind.group:
        return SizedBox.square(
          dimension: 56,
          child: Stack(
            children: <Widget>[
              PositionedDirectional(
                start: 0,
                top: 0,
                child: Avatar(name: name, image: image),
              ),
              PositionedDirectional(
                end: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.bgSurface, width: 2),
                  ),
                  child: Avatar(
                    name: name,
                    size: AvatarSize.s32,
                    image: secondImage,
                  ),
                ),
              ),
            ],
          ),
        );
      case ConversationKind.direct || ConversationKind.request:
        return Avatar(name: name, size: AvatarSize.s56, image: image);
    }
  }
}
