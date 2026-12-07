import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Message Bubble` Side axis (278:2027).
enum MessageSide { sent, received }

/// The Figma `Message Bubble` Kind axis.
enum MessageKind { text, sharedLook, orderCard, deleted, storyReply, system }

/// The Figma `Message Bubble` State axis; Sending, Sent, Failed and Read
/// are the delivery states of a sent bubble (MI-18).
enum MessageDelivery { sending, sent, failed, read }

/// MessageBubble — the Figma `Message Bubble` set (278:2027): one chat
/// message. Text bubbles carry the violet (sent) or hairline (received)
/// fill with the 4 px tail corner; Shared Look and Order Card show a card;
/// Story Reply shows the story thumb above the text; Deleted and System
/// are centred notes. A sent bubble shows its delivery line; Failed adds
/// a Retry. [card] is the Shared Look or Order card body.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.side,
    required this.kind,
    this.text,
    this.delivery = MessageDelivery.sent,
    this.avatarName,
    this.avatarImage,
    this.showAvatar = false,
    this.card,
    this.storyImage,
    this.storyLabel = 'Replied to a story',
    this.deliveryLabels = defaultDeliveryLabels,
    this.retryLabel = 'Retry',
    this.reaction,
    this.onRetry,
    this.onLongPress,
    super.key,
  });

  /// The delivery wording: no Seen line, read receipts are not ruled.
  static const Map<MessageDelivery, String> defaultDeliveryLabels =
      <MessageDelivery, String>{
        MessageDelivery.sending: 'Sending…',
        MessageDelivery.sent: 'Sent',
        MessageDelivery.failed: 'Not sent. Tap to retry',
        MessageDelivery.read: 'Sent',
      };

  final MessageSide side;
  final MessageKind kind;
  final String? text;
  final MessageDelivery delivery;
  final String? avatarName;
  final ImageProvider<Object>? avatarImage;
  final bool showAvatar;
  final Widget? card;
  final ImageProvider<Object>? storyImage;
  final String storyLabel;
  final Map<MessageDelivery, String> deliveryLabels;
  final String retryLabel;
  final VoidCallback? onRetry;
  final VoidCallback? onLongPress;

  /// The quick reaction the viewer left, drawn under the bubble.
  final String? reaction;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final sent = side == MessageSide.sent;
    if (kind == MessageKind.system) return DateDivider(label: text ?? '');
    final failed = delivery == MessageDelivery.failed;
    final body = switch (kind) {
      MessageKind.sharedLook || MessageKind.orderCard => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: card ?? const SizedBox.shrink(),
      ),
      MessageKind.storyReply => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            storyLabel,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AppSpaceTokens.s6),
          AppPhoto(
            image: storyImage,
            width: 48,
            height: 86,
            radius: context.appRadii.md,
          ),
          const SizedBox(height: AppSpaceTokens.s6),
          _TextBubble(text: text ?? '', sent: sent),
        ],
      ),
      MessageKind.deleted => _DeletedBubble(text: text ?? ''),
      _ => _TextBubble(text: text ?? '', sent: sent, failed: failed),
    };
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        if (sent && delivery == MessageDelivery.sending) ...<Widget>[
          Icon(AppIcons.clock, size: 16, color: colors.textSecondary),
          const SizedBox(width: AppSpaceTokens.s8),
        ],
        if (!sent) ...<Widget>[
          SizedBox.square(
            dimension: 24,
            child: showAvatar
                ? Avatar(
                    name: avatarName ?? '',
                    size: AvatarSize.xs,
                    image: avatarImage,
                  )
                : null,
          ),
          const SizedBox(width: AppSpaceTokens.s8),
        ],
        Flexible(
          child: GestureDetector(onLongPress: onLongPress, child: body),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s2,
      ),
      child: Column(
        crossAxisAlignment: sent
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: <Widget>[
          row,
          if (reaction != null)
            Padding(
              padding: EdgeInsets.only(
                top: AppSpaceTokens.s4,
                left: sent ? 0 : 24 + AppSpaceTokens.s8,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                  vertical: AppSpaceTokens.s2,
                ),
                decoration: BoxDecoration(
                  color: colors.bgSurface,
                  borderRadius: BorderRadius.circular(context.appRadii.full),
                  border: Border.all(color: colors.lineHairline),
                ),
                child: Text(reaction!, style: const TextStyle(fontSize: 14)),
              ),
            ),
          if (sent && delivery == MessageDelivery.failed)
            AppTapArea(
              onPressed: onRetry,
              radius: BorderRadius.circular(context.appRadii.sm),
              semanticLabel: retryLabel,
              builder: (context, state) => Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s4,
                  children: <Widget>[
                    Icon(
                      LucideIcons.circleAlert,
                      size: 12,
                      color: colors.stateDanger,
                    ),
                    Text(
                      deliveryLabels[delivery] ?? '',
                      style: type.caption.copyWith(color: colors.stateDanger),
                    ),
                  ],
                ),
              ),
            )
          else if (sent && delivery != MessageDelivery.sending)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
              child: Text(
                deliveryLabels[delivery] ?? '',
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The Figma Deleted bubble: an outlined pill with a ban glyph.
class _DeletedBubble extends StatelessWidget {
  const _DeletedBubble({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s14,
        vertical: AppSpaceTokens.s10,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(context.appRadii.full),
        border: Border.all(color: colors.lineHairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Icon(AppIcons.block, size: 16, color: colors.textSecondary),
          Flexible(
            child: Text(
              text,
              style: context.appType.body.copyWith(color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _TextBubble extends StatelessWidget {
  const _TextBubble({
    required this.text,
    required this.sent,
    this.failed = false,
  });

  final String text;
  final bool sent;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radii = context.appRadii;
    final big = Radius.circular(radii.xl);
    final tail = Radius.circular(radii.xs);
    return Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s14,
        vertical: AppSpaceTokens.s10,
      ),
      decoration: BoxDecoration(
        color: sent ? colors.accentDefault : colors.lineHairline,
        borderRadius: BorderRadius.only(
          topLeft: big,
          topRight: big,
          bottomLeft: sent ? big : tail,
          bottomRight: sent ? tail : big,
        ),
        border: failed ? Border.all(color: colors.stateDanger) : null,
      ),
      child: Text(
        text,
        style: context.appType.body.copyWith(
          color: sent ? colors.textOnAccent : colors.textPrimary,
        ),
      ),
    );
  }
}

/// The card inside a Shared Look or Order Card bubble: a 56 px look, two
/// lines of text, an optional status badge and a "View" button.
class MessageCardBody extends StatelessWidget {
  const MessageCardBody({
    required this.title,
    required this.subtitle,
    required this.image,
    this.badge,
    this.actionLabel,
    this.onAction,
    this.large = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final ImageProvider<Object>? image;
  final String? badge;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Shared Look draws the look wide above the text.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: type.caption.copyWith(color: colors.textSecondary),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (large) ...<Widget>[
            AspectRatio(
              aspectRatio: 4 / 5,
              child: AppPhoto(image: image, radius: context.appRadii.md),
            ),
            const SizedBox(height: AppSpaceTokens.s10),
            text,
          ] else
            Row(
              children: <Widget>[
                AppPhoto(
                  image: image,
                  width: 56,
                  height: 56,
                  radius: context.appRadii.md,
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(child: text),
              ],
            ),
          if (badge != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s10),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AppBadge(label: badge!),
              ),
            ),
          if (actionLabel != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s10),
              child: AppTapArea(
                onPressed: onAction,
                radius: BorderRadius.circular(context.appRadii.md),
                semanticLabel: actionLabel,
                builder: (context, state) => Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.bgRaised,
                    borderRadius: BorderRadius.circular(context.appRadii.md),
                  ),
                  child: Text(
                    actionLabel!,
                    style: type.button.copyWith(color: colors.textPrimary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
