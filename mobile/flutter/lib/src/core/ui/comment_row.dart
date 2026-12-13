import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/author_name_tap.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/role_badge.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Comment Row` Surface axis (500:3280): Feed sits on the page
/// surface, Reels on the dark comments sheet.
enum CommentSurface { feed, reels }

/// The Figma `Comment Row` Kind axis: a comment, the post author's comment
/// (an "Author" tag and the text in the accent) or an indented reply.
enum CommentKind { comment, author, reply }

/// CommentRow — the Figma `Comment Row` set (500:3280): a 44 dp story ring,
/// the name and age (and the Author tag), the text, a 44 dp Reply target and
/// the inline like with its count. Replies indent one ring under their
/// parent. [likeCount] arrives formatted.
class CommentRow extends StatelessWidget {
  const CommentRow({
    required this.name,
    required this.image,
    required this.text,
    required this.age,
    this.kind = CommentKind.comment,
    this.indent = false,
    this.surface = CommentSurface.feed,
    this.likeCount,
    this.liked = false,
    this.authorLabel,
    this.replyLabel,
    this.replyText,
    this.profileLabel,
    this.pressVerified = false,
    this.buyerVerified = false,
    this.onPressVerified,
    this.ring = StoryRingKind.none,
    this.onLike,
    this.onReply,
    this.onAuthor,
    this.onLongPress,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String text;
  final String age;
  final CommentKind kind;

  /// Indents the row under its parent; a reply by the post's author takes
  /// [CommentKind.author] and this together.
  final bool indent;
  final CommentSurface surface;
  final String? likeCount;
  final bool liked;
  final String? authorLabel;
  final String? replyLabel;

  /// The visible Reply word; [replyLabel] is its accessible name.
  final String? replyText;

  /// Accessible name of the avatar; "View name profile" when null.
  final String? profileLabel;

  /// The author is verified press or a verified buyer: a mark by the name.
  final bool pressVerified;
  final bool buyerVerified;

  /// Opens the author's press profile from the press mark.
  final VoidCallback? onPressVerified;
  final StoryRingKind ring;
  final VoidCallback? onLike;
  final VoidCallback? onReply;
  final VoidCallback? onAuthor;

  /// Opens the row's actions (Report Comment).
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final reels = surface == CommentSurface.reels;
    final ink = reels ? colors.textOnMedia : colors.textPrimary;
    final soft = reels ? colors.textOnMediaSoft : colors.textSecondary;
    final reply = kind == CommentKind.reply || indent;
    final author = kind == CommentKind.author;
    final textInk = ink;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          reply
              ? AppLayoutTokens.pageMargin + 44 + AppLayoutTokens.itemGap
              : AppLayoutTokens.pageMargin,
          AppSpaceTokens.s8,
          AppSpaceTokens.s10,
          AppSpaceTokens.s8,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            StoryRing(
              name: name,
              image: image,
              kind: ring,
              size: StoryRingSize.s,
              onPressed: onAuthor,
              semanticLabel: profileLabel ?? context.l10n.feedViewProfile(name),
            ),
            const SizedBox(width: AppLayoutTokens.itemGap),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      height: author ? 24 : 20,
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: AuthorNameTap(
                              onPressed: onAuthor,
                              child: UserText(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.name.copyWith(
                                  color: ink,
                                  fontSize: 13,
                                  height: 20 / 13,
                                ),
                              ),
                            ),
                          ),
                          if (pressVerified || buyerVerified) ...<Widget>[
                            const SizedBox(width: AppSpaceTokens.s4),
                            RoleVerifiedMarks(
                              pressVerified: pressVerified,
                              buyerVerified: buyerVerified,
                              onPressedPress: onPressVerified,
                            ),
                          ],
                          const SizedBox(width: AppSpaceTokens.s6),
                          Text(age, style: type.caption.copyWith(color: soft)),
                          if (author) ...<Widget>[
                            const SizedBox(width: AppSpaceTokens.s6),
                            Container(
                              height: 20,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpaceTokens.s8,
                              ),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: reels
                                    ? AppColors.light.accentTint
                                    : colors.accentTint,
                                borderRadius: BorderRadius.circular(
                                  context.appRadii.full,
                                ),
                              ),
                              child: Text(
                                authorLabel ?? context.l10n.commentsAuthorTag,
                                style: type.label.copyWith(
                                  color: reels
                                      ? AppColors.light.textPrimary
                                      : colors.accentPressed,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Text.rich(
                      textDirection: contentDirection(text),
                      _withMention(
                        text,
                        type.body.copyWith(color: textInk),
                        reels ? colors.violetSoft : colors.accentPressed,
                      ),
                    ),
                    AppTapArea(
                      onPressed: onReply,
                      radius: BorderRadius.circular(context.appRadii.sm),
                      semanticLabel: replyLabel ?? context.l10n.commentsReply,
                      builder: (context, state) => Container(
                        constraints: const BoxConstraints(
                          minWidth: AppLayoutTokens.touchTarget,
                          minHeight: AppLayoutTokens.touchTarget,
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          replyText ?? context.l10n.commentsReply,
                          style: type.label.copyWith(color: soft),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            MediaAction(
              kind: MediaActionKind.like,
              layout: reels ? MediaActionLayout.rail : MediaActionLayout.inline,
              active: liked,
              count: likeCount,
              countSlot: reels ? null : 32,
              onPressed: onLike,
              semanticLabel: liked
                  ? context.l10n.commentsUnlikeLabel
                  : context.l10n.commentsLikeLabel,
            ),
          ],
        ),
      ),
    );
  }
}

/// [text] with a leading @mention in [mention] when one is given.
TextSpan _withMention(String text, TextStyle style, Color? mention) {
  final match = mention == null
      ? null
      : RegExp('^@[A-Za-z0-9_.]+').firstMatch(text);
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

/// CommentRowSkeleton — [CommentRow]'s loading layout: the 44 dp ring, the
/// name and age line, two text lines, the Reply target and the like slot, on
/// the row's own padding. [reply] indents it one ring like a reply.
class CommentRowSkeleton extends StatelessWidget {
  const CommentRowSkeleton({this.reply = false, super.key});

  final bool reply;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        reply
            ? AppLayoutTokens.pageMargin + 44 + AppLayoutTokens.itemGap
            : AppLayoutTokens.pageMargin,
        AppSpaceTokens.s8,
        AppSpaceTokens.s10,
        AppSpaceTokens.s8,
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Skeleton.block(width: 44, height: 44, round: true),
          SizedBox(width: AppLayoutTokens.itemGap),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: AppSpaceTokens.s10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    height: 20,
                    child: Row(
                      spacing: AppSpaceTokens.s6,
                      children: <Widget>[
                        Skeleton.block(width: 96, height: 12),
                        Skeleton.block(width: 28, height: 12),
                      ],
                    ),
                  ),
                  SizedBox(height: AppSpaceTokens.s4),
                  Skeleton.block(width: double.infinity, height: 14),
                  SizedBox(height: AppSpaceTokens.s8),
                  Skeleton.block(width: 180, height: 14),
                  SizedBox(
                    height: AppLayoutTokens.touchTarget,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Skeleton.block(width: 32, height: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox.square(
            dimension: AppLayoutTokens.touchTarget,
            child: Center(
              child: Skeleton.block(width: 20, height: 20, round: true),
            ),
          ),
        ],
      ),
    ),
  );
}
