import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/date_divider.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Message Bubble` Side axis (278:2027).
enum MessageSide { sent, received }

/// The Figma `Message Bubble` Kind axis.
enum MessageKind {
  text,
  photo,
  sharedLook,
  orderCard,
  deleted,
  storyReply,
  system,
}

/// The message a reply quotes, as the bubble draws it.
@immutable
class BubbleQuote {
  const BubbleQuote({
    required this.author,
    required this.text,
    this.deleted = false,
    this.onTap,
  });

  final String author;
  final String text;
  final bool deleted;

  /// Scrolls the thread to the original.
  final VoidCallback? onTap;
}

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
    this.storyLabel,
    this.deliveryLabels,
    this.retryLabel,
    this.reaction,
    this.photos = const <ImageProvider<Object>>[],
    this.onPhotoTap,
    this.quote,
    this.onReply,
    this.onRetry,
    this.onLongPress,
    super.key,
  });

  /// The delivery wording: no Seen line, read receipts are not ruled.
  static Map<MessageDelivery, String> defaultDeliveryLabelsFor(
    AppLocalizations l10n,
  ) => <MessageDelivery, String>{
    MessageDelivery.sending: l10n.chatSending,
    MessageDelivery.sent: l10n.chatDelivered,
    MessageDelivery.failed: l10n.chatNotSent,
    MessageDelivery.read: l10n.chatDelivered,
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
  final String? storyLabel;
  final Map<MessageDelivery, String>? deliveryLabels;
  final String? retryLabel;
  final VoidCallback? onRetry;
  final VoidCallback? onLongPress;

  /// A photo message's pictures in order; a tap opens them full screen.
  final List<ImageProvider<Object>> photos;
  final ValueChanged<int>? onPhotoTap;

  /// The message this one replies to, drawn above it.
  final BubbleQuote? quote;

  /// Swiping the bubble sideways asks to reply to it.
  final VoidCallback? onReply;

  /// The quick reaction the viewer left, drawn under the bubble.
  final String? reaction;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final sent = side == MessageSide.sent;
    if (kind == MessageKind.system) return DateDivider(label: text ?? '');
    final failed = delivery == MessageDelivery.failed;
    final deliveryLabels =
        this.deliveryLabels ?? defaultDeliveryLabelsFor(context.l10n);
    final body = switch (kind) {
      MessageKind.sharedLook || MessageKind.orderCard => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: card ?? const SizedBox.shrink(),
      ),
      MessageKind.storyReply => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            storyLabel ?? context.l10n.uiBRepliedToStory,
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
      MessageKind.photo => Column(
        crossAxisAlignment: sent
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s4,
        children: <Widget>[
          _PhotoGrid(photos: photos, onTap: onPhotoTap, failed: failed),
          if (text != null && text!.isNotEmpty)
            _TextBubble(text: text!, sent: sent, failed: failed),
        ],
      ),
      _ => _TextBubble(text: text ?? '', sent: sent, failed: failed),
    };
    final quoted = quote;
    final content = quoted == null
        ? body
        : Column(
            crossAxisAlignment: sent
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpaceTokens.s4,
            children: <Widget>[
              _QuoteChip(quote: quoted, sent: sent),
              body,
            ],
          );
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        if (sent && delivery == MessageDelivery.sending) ...<Widget>[
          Icon(
            AppIcons.clock,
            size: AppIconTokens.small,
            color: colors.textSecondary,
          ),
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
          child: GestureDetector(onLongPress: onLongPress, child: content),
        ),
      ],
    );
    final swipeable = onReply == null || kind == MessageKind.deleted
        ? row
        : _SwipeToReply(sent: sent, onReply: onReply!, child: row);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.pageMargin,
        vertical: AppSpaceTokens.s2,
      ),
      child: Column(
        crossAxisAlignment: sent
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: <Widget>[
          swipeable,
          if (reaction != null)
            Padding(
              padding: EdgeInsetsDirectional.only(
                top: AppSpaceTokens.s4,
                start: sent ? 0 : AppSpaceTokens.s24 + AppSpaceTokens.s8,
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
              semanticLabel: retryLabel ?? context.l10n.screenRetry,
              builder: (context, state) => ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpaceTokens.s4,
                  children: <Widget>[
                    Icon(
                      AppIcons.alertCircle,
                      size: AppIconTokens.micro,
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

/// Slides a bubble toward the middle of the screen while it is dragged and
/// asks to reply once it passes the threshold; the bubble springs back.
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({
    required this.sent,
    required this.onReply,
    required this.child,
  });

  final bool sent;
  final VoidCallback onReply;
  final Widget child;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const double _threshold = 56;
  static const double _max = 80;
  double _drag = 0;
  bool _armed = false;

  /// Sent bubbles sit at the right and slide left; received slide right.
  double get _sign => widget.sent ? -1 : 1;

  void _update(DragUpdateDetails d) {
    final next = (_drag + d.delta.dx * _sign).clamp(0, _max).toDouble();
    if (!_armed && next >= _threshold) {
      _armed = true;
      unawaited(HapticFeedback.selectionClick());
    }
    setState(() => _drag = next);
  }

  void _end([DragEndDetails? _]) {
    if (_armed) widget.onReply();
    setState(() {
      _drag = 0;
      _armed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final progress = (_drag / _threshold).clamp(0, 1).toDouble();
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: _end,
      child: Stack(
        alignment: widget.sent
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        children: <Widget>[
          Positioned.directional(
            textDirection: Directionality.of(context),
            start: widget.sent ? null : 0,
            end: widget.sent ? 0 : null,
            top: 0,
            bottom: 0,
            child: Center(
              child: Opacity(
                opacity: progress,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    AppIcons.reply,
                    size: AppIconTokens.small,
                    color: colors.accentPressed,
                  ),
                ),
              ),
            ),
          ),
          Transform.translate(
            offset: Offset(_drag * _sign, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// The quoted message above a reply: the author, two lines of its words and
/// a bar on the side the bubble does not hug. A tap scrolls to the original.
class _QuoteChip extends StatelessWidget {
  const _QuoteChip({required this.quote, required this.sent});

  final BubbleQuote quote;
  final bool sent;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radii = context.appRadii;
    return AppTapArea(
      onPressed: quote.onTap,
      radius: BorderRadius.circular(radii.md),
      semanticLabel: '${quote.author}: ${quote.text}',
      builder: (context, state) => Container(
        constraints: const BoxConstraints(maxWidth: 260),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s10,
          vertical: AppSpaceTokens.s6,
        ),
        decoration: BoxDecoration(
          color: colors.bgRaised,
          borderRadius: BorderRadius.circular(radii.md),
          border: Border(
            left: sent
                ? BorderSide.none
                : BorderSide(color: colors.accentDefault, width: 3),
            right: sent
                ? BorderSide(color: colors.accentDefault, width: 3)
                : BorderSide.none,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            UserText(
              quote.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.caption.copyWith(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            UserText(
              quote.deleted ? context.l10n.chatQuoteDeleted : quote.text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pictures of a photo message: one wide, two side by side, three or
/// more in a two-column grid of up to four with a +N on the last.
class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({required this.photos, this.onTap, this.failed = false});

  final List<ImageProvider<Object>> photos;
  final ValueChanged<int>? onTap;
  final bool failed;

  static const double _width = 240;
  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radii = context.appRadii;
    final shown = photos.take(4).toList();
    final extra = photos.length - shown.length;
    Widget tile(int i, double w, double h) => Semantics(
      button: onTap != null,
      label: context.l10n.chatPhotoOpen,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap == null ? null : () => onTap!(i),
        child: Stack(
          children: <Widget>[
            AppPhoto(image: shown[i], width: w, height: h),
            if (extra > 0 && i == shown.length - 1)
              Positioned.fill(
                child: ColoredBox(
                  color: colors.textPrimary.withValues(alpha: 0.5),
                  child: Center(
                    child: Text(
                      '+$extra',
                      style: context.appType.heading.copyWith(
                        color: colors.bgSurface,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    const half = (_width - _gap) / 2;
    final grid = switch (shown.length) {
      0 => const SizedBox.shrink(),
      1 => tile(0, _width, _width * 1.25),
      2 => Row(
        mainAxisSize: MainAxisSize.min,
        spacing: _gap,
        children: <Widget>[
          tile(0, half, half * 1.4),
          tile(1, half, half * 1.4),
        ],
      ),
      _ => Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: <Widget>[
          for (var i = 0; i < shown.length; i++) tile(i, half, half),
        ],
      ),
    };
    return Container(
      width: _width,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radii.xl),
        border: failed ? Border.all(color: colors.stateDanger) : null,
      ),
      child: grid,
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
          Icon(
            AppIcons.block,
            size: AppIconTokens.small,
            color: colors.textSecondary,
          ),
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
        borderRadius: BorderRadiusDirectional.only(
          topStart: big,
          topEnd: big,
          bottomStart: sent ? big : tail,
          bottomEnd: sent ? tail : big,
        ),
        border: failed ? Border.all(color: colors.stateDanger) : null,
      ),
      child: UserText(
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
                alignment: AlignmentDirectional.centerStart,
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
