import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_row.dart' show LucideHeart;
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Comment Row` Surface axis (500:3280): Feed sits on the page
/// surface, Reels on the dark comments sheet.
enum CommentSurface { feed, reels }

/// The Figma `Comment Row` Kind axis: a comment, the post author's comment
/// (an "Author" tag) or an indented reply.
enum CommentKind { comment, author, reply }

/// CommentRow — the Figma `Comment Row` set (500:3280): avatar, name and
/// age, the text, a Reply link and the like heart with its count. Replies
/// indent under their parent. [likeCount] arrives formatted.
class CommentRow extends StatelessWidget {
  const CommentRow({
    required this.name,
    required this.image,
    required this.text,
    required this.age,
    this.kind = CommentKind.comment,
    this.surface = CommentSurface.feed,
    this.likeCount,
    this.liked = false,
    this.authorLabel = 'Author',
    this.replyLabel = 'Reply',
    this.onLike,
    this.onReply,
    this.onAuthor,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String text;
  final String age;
  final CommentKind kind;
  final CommentSurface surface;
  final String? likeCount;
  final bool liked;
  final String authorLabel;
  final String replyLabel;
  final VoidCallback? onLike;
  final VoidCallback? onReply;
  final VoidCallback? onAuthor;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final reels = surface == CommentSurface.reels;
    final ink = reels ? colors.textOnMedia : colors.textPrimary;
    final soft = reels ? colors.textOnMediaSoft : colors.textSecondary;
    final reply = kind == CommentKind.reply;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        reply ? AppSpaceTokens.s16 + 44 : AppSpaceTokens.s16,
        AppSpaceTokens.s8,
        AppSpaceTokens.s4,
        AppSpaceTokens.s8,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppTapArea(
            onPressed: onAuthor,
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: name,
            builder: (context, state) => Avatar(
              name: name,
              size: reply ? AvatarSize.xs : AvatarSize.s32,
              image: image,
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.name.copyWith(color: ink),
                      ),
                    ),
                    if (kind == CommentKind.author) ...<Widget>[
                      const SizedBox(width: AppSpaceTokens.s6),
                      Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.accentTint,
                          borderRadius: BorderRadius.circular(
                            context.appRadii.full,
                          ),
                        ),
                        child: Text(
                          authorLabel,
                          style: type.label.copyWith(
                            color: colors.accentPressed,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: AppSpaceTokens.s8),
                    Text(age, style: type.caption.copyWith(color: soft)),
                  ],
                ),
                Text(text, style: type.body.copyWith(color: ink)),
                if (!reply)
                  AppTapArea(
                    onPressed: onReply,
                    radius: BorderRadius.circular(context.appRadii.sm),
                    semanticLabel: replyLabel,
                    builder: (context, state) => Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        replyLabel,
                        style: type.label.copyWith(color: soft),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          AppTapArea(
            onPressed: onLike,
            radius: BorderRadius.circular(context.appRadii.full),
            semanticLabel: liked ? 'Unlike comment' : 'Like comment',
            selected: liked ? true : null,
            builder: (context, state) => ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  LucideHeart(
                    color: liked ? colors.accentDefault : soft,
                    filled: liked,
                    size: 18,
                  ),
                  if (likeCount != null)
                    Text(likeCount!, style: type.caption.copyWith(color: soft)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// [text] with a leading @mention in [mention] when one is given.
TextSpan _withMention(String text, TextStyle style, Color? mention) {
  final match = mention == null
      ? null
      : RegExp(r'^@[A-Za-z0-9_.]+').firstMatch(text);
  if (match == null) return TextSpan(text: text, style: style);
  return TextSpan(
    style: style,
    children: <InlineSpan>[
      TextSpan(
        text: match.group(0),
        style: style.copyWith(color: mention),
      ),
      TextSpan(text: text.substring(match.end)),
    ],
  );
}
