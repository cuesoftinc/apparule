import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/author_name_tap.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/double_tap_like.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart' show feedPhotoAspect;
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Feed Post` Kind axis (290:2491).
enum FeedPostKind { organic, sponsored }

/// Which part of the card is drawn: all of it, or on an expanded window the
/// media beside the details (header, actions, price, caption, age).
enum FeedPostPart { full, media, details }

/// FeedPost — the Figma `Feed Post` set (290:2491), edge to edge. Header
/// (small ring, name, "City · Made to Measure" or "Sponsored", optional
/// Follow chip, menu), a 4:5 media slot with carousel dots, then the action
/// row (like, comment, repost, share, try-on), the price line with symbol
/// (C60) and a Fits You badge, a two line caption, the comments link and
/// the age. Sponsored shows the chip over the media, the CTA row, and no
/// repost or follow. Values are plain strings: counts and prices arrive
/// formatted (`formatCount`, `formatMoney`).
class FeedPost extends StatefulWidget {
  const FeedPost({
    required this.authorName,
    required this.media,
    required this.caption,
    required this.age,
    this.kind = FeedPostKind.organic,
    this.part = FeedPostPart.full,
    this.authorSubtitle,
    this.authorImage,
    this.ring = StoryRingKind.seen,
    this.repostedBy,
    this.following = true,
    this.mediaCount = 1,
    this.mediaIndex = 0,
    this.price,
    this.convertedLine,
    this.fitsYouLabel,
    this.commentsLabel,
    this.ctaLabel,
    this.doubleTapToLike = true,
    this.liked = false,
    this.saved = false,
    this.reposted = false,
    this.likeCount,
    this.likedLine,
    this.commentCount,
    this.repostCount,
    this.shareCount,
    this.moreLabel,
    this.onAuthor,
    this.onFollow,
    this.onMenu,
    this.onLike,
    this.onComment,
    this.onRepost,
    this.onShare,
    this.onSave,
    this.onTryOn,
    this.onCta,
    this.onSponsored,
    this.onOpenComments,
    this.onOpen,
    super.key,
  });

  final FeedPostKind kind;
  final FeedPostPart part;
  final String authorName;

  /// Second header line; "Sponsored" is used when [kind] is sponsored.
  final String? authorSubtitle;
  final ImageProvider<Object>? authorImage;
  final StoryRingKind ring;

  /// "Reposted by Sartoria Marchetti" row (RP2).
  final String? repostedBy;

  /// A followed author shows no Follow chip.
  final bool following;

  /// The media: an image, a carousel or a Reel Card's player.
  final Widget media;
  final int mediaCount;
  final int mediaIndex;
  final String caption;
  final String age;
  final String? price;
  final String? convertedLine;
  final String? fitsYouLabel;
  final String? commentsLabel;
  final String? ctaLabel;
  final bool liked;

  /// A double tap on the media sets the like through [onLike]. Off for
  /// media that carries its own tap (a Reel Card) and always off when
  /// sponsored.
  final bool doubleTapToLike;
  final bool saved;
  final bool reposted;
  final String? likeCount;

  /// The bold line under the actions ("27 likes"); none when null.
  final String? likedLine;
  final String? commentCount;
  final String? repostCount;
  final String? shareCount;
  final String? moreLabel;
  final VoidCallback? onAuthor;
  final VoidCallback? onFollow;
  final VoidCallback? onMenu;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onRepost;
  final VoidCallback? onShare;
  final VoidCallback? onSave;
  final VoidCallback? onTryOn;
  final VoidCallback? onCta;
  final VoidCallback? onSponsored;
  final VoidCallback? onOpenComments;

  /// A single tap on the media (opens Post Detail from a list).
  final VoidCallback? onOpen;

  /// Below this width (an iPad grid card, C84) the action row draws each
  /// count under its glyph, so the four actions keep one line.
  static const double stackedActionsBelow = 380;

  /// Instagram's side margin of a post's header, text and actions.
  static const double sideMargin = AppSpaceTokens.s16;

  @override
  State<FeedPost> createState() => _FeedPostState();
}

class _FeedPostState extends State<FeedPost> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final sponsored = widget.kind == FeedPostKind.sponsored;
    final subtitle = sponsored
        ? context.l10n.homeStorySponsored
        : (widget.authorSubtitle ?? '');
    final showMedia = widget.part != FeedPostPart.details;
    final showDetails = widget.part != FeedPostPart.media;
    return ColoredBox(
      color: colors.bgSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (showDetails && widget.repostedBy != null)
            Container(
              constraints: const BoxConstraints(
                minHeight: AppLayoutTokens.touchTarget,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: AppLayoutTokens.pageMargin,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    AppIcons.repost,
                    size: AppIconTokens.small,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: AppSpaceTokens.s8),
                  Flexible(
                    child: Text(
                      widget.repostedBy!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
          if (showDetails) _header(context, subtitle, sponsored),
          if (showMedia)
            Stack(
              children: <Widget>[
                ClipRect(
                  child: AspectRatio(
                    aspectRatio: feedPhotoAspect,
                    child: DoubleTapLike(
                      enabled:
                          widget.doubleTapToLike &&
                          !sponsored &&
                          widget.onLike != null,
                      liked: widget.liked,
                      onLike: widget.onLike,
                      onTap: widget.onOpen,
                      child: widget.media,
                    ),
                  ),
                ),
                if (widget.mediaCount > 1)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: AppSpaceTokens.s12,
                    child: Center(
                      child: AppPageDots(
                        page: widget.mediaIndex + 1,
                        count: widget.mediaCount,
                      ),
                    ),
                  ),
                if (sponsored)
                  PositionedDirectional(
                    start: AppSpaceTokens.s12,
                    bottom: 0,
                    child: SponsoredChip(onPressed: widget.onSponsored),
                  ),
              ],
            ),
          if (showDetails && sponsored && widget.ctaLabel != null)
            _cta(context),
          if (showDetails) _actions(context, sponsored),
          if (showDetails && widget.likedLine != null) _likes(context),
          if (showDetails && widget.price != null) _priceRow(context),
          if (showDetails)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: FeedPost.sideMargin,
              ),
              child: _caption(context),
            ),
          if (showDetails && widget.commentsLabel != null)
            AppTapArea(
              onPressed: widget.onOpenComments,
              radius: BorderRadius.zero,
              semanticLabel: widget.commentsLabel,
              builder: (context, state) => Container(
                constraints: const BoxConstraints(
                  minHeight: AppLayoutTokens.touchTarget,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: FeedPost.sideMargin,
                ),
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  widget.commentsLabel!,
                  style: type.body.copyWith(color: colors.textSecondary),
                ),
              ),
            ),
          if (showDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                FeedPost.sideMargin,
                0,
                FeedPost.sideMargin,
                AppSpaceTokens.s28,
              ),
              child: Text(
                widget.age,
                style: type.micro12.copyWith(color: colors.textSecondary),
              ),
            ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String subtitle, bool sponsored) {
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: FeedPost.sideMargin - AppSpaceTokens.s2,
        end: AppSpaceTokens.s4,
        top: AppSpaceTokens.s4,
        bottom: AppSpaceTokens.s4,
      ),
      child: Row(
        children: <Widget>[
          StoryRing(
            name: widget.authorName,
            image: widget.authorImage,
            kind: widget.ring,
            size: StoryRingSize.post,
            onPressed: widget.onAuthor,
          ),
          const SizedBox(width: AppSpaceTokens.s8),
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: AuthorNameTap(
                onPressed: widget.onAuthor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.authorName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.name.copyWith(color: colors.textPrimary),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.micro12.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (!widget.following && !sponsored && widget.onFollow != null)
            AppTapArea(
              onPressed: widget.onFollow,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: context.l10n.uiBFollowName(widget.authorName),
              builder: (context, state) => SizedBox(
                height: AppLayoutTokens.touchTarget,
                child: Center(
                  child: Container(
                    height: AppLayoutTokens.controlHeightSm - AppSpaceTokens.s4,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s12,
                    ),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(
                        context.appRadii.full,
                      ),
                      border: Border.all(color: colors.lineHairline),
                    ),
                    child: Text(
                      context.l10n.reelsFollow,
                      style: type.label.copyWith(color: colors.textPrimary),
                    ),
                  ),
                ),
              ),
            ),
          MediaAction(
            kind: MediaActionKind.menu,
            onPressed: widget.onMenu,
            semanticLabel: context.l10n.postOptionsLabel,
          ),
        ],
      ),
    );
  }

  Widget _cta(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: widget.onCta,
      radius: BorderRadius.zero,
      semanticLabel: widget.ctaLabel,
      builder: (context, state) => Container(
        height: AppLayoutTokens.touchTarget,
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.lineHairline)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                widget.ctaLabel!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.appType.button.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.sm,
              color: colors.accentPressed,
            ),
          ],
        ),
      ),
    );
  }

  Widget _actions(BuildContext context, bool sponsored) {
    if (!context.windowClass.isCompact) {
      // The stacked row needs each glyph's 44 px target beside Try On and
      // Save; narrower than that, the inline row wraps as on a phone.
      final ends =
          (widget.onTryOn != null ? 1 : 0) + (widget.onSave != null ? 1 : 0);
      final least = 2 * AppSpaceTokens.s8 + (4 + ends) * 48.0;
      return LayoutBuilder(
        builder: (context, box) =>
            box.maxWidth < FeedPost.stackedActionsBelow && box.maxWidth >= least
            ? _stackedActions(context, sponsored)
            : _inlineActions(context, sponsored),
      );
    }
    return _inlineActions(context, sponsored);
  }

  /// The action row with each count under its glyph, for a card narrower
  /// than [FeedPost.stackedActionsBelow] in the iPad grid (C84): the inline
  /// row would wrap Share onto a second line there.
  Widget _stackedActions(BuildContext context, bool sponsored) {
    final colors = context.appColors;
    final style = context.appType.count.copyWith(color: colors.textPrimary);
    // Each action shares the row, so a long count or a large text size
    // shortens the count instead of pushing the row past the card.
    Widget stacked(MediaAction action, String? count) => Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          action,
          if (count != null)
            Transform.translate(
              offset: const Offset(0, -AppSpaceTokens.s6),
              child: Text(
                count,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s4,
        AppSpaceTokens.s2,
        AppSpaceTokens.s4,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                stacked(
                  MediaAction(
                    kind: MediaActionKind.like,
                    active: widget.liked,
                    onPressed: widget.onLike,
                    semanticLabel: widget.liked
                        ? context.l10n.reelsUnlike
                        : context.l10n.reelsLike,
                  ),
                  widget.likeCount,
                ),
                stacked(
                  MediaAction(
                    kind: MediaActionKind.comment,
                    onPressed: widget.onComment,
                    semanticLabel: context.l10n.reelsComment,
                  ),
                  widget.commentCount,
                ),
                if (!sponsored && widget.onRepost != null)
                  stacked(
                    MediaAction(
                      kind: MediaActionKind.repost,
                      active: widget.reposted,
                      onPressed: widget.onRepost,
                      semanticLabel: widget.reposted
                          ? context.l10n.reelsRemoveRepost
                          : context.l10n.reelsRepost,
                    ),
                    widget.repostCount,
                  ),
                stacked(
                  MediaAction(
                    kind: MediaActionKind.share,
                    onPressed: widget.onShare,
                    semanticLabel: context.l10n.vaultShare,
                  ),
                  widget.shareCount,
                ),
              ],
            ),
          ),
          ..._endActions(context),
        ],
      ),
    );
  }

  /// Try On and Save at the end of the action row.
  List<Widget> _endActions(BuildContext context) => <Widget>[
    if (widget.onTryOn != null)
      AppTapArea(
        onPressed: widget.onTryOn,
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: context.l10n.copy001,
        builder: (context, state) => SizedBox.square(
          dimension: AppLayoutTokens.touchTarget,
          child: Icon(
            AppIcons.tryOn,
            size: AppIconTokens.md,
            color: context.appColors.textPrimary,
          ),
        ),
      ),
    if (widget.onSave != null)
      MediaAction(
        kind: MediaActionKind.save,
        active: widget.saved,
        onPressed: widget.onSave,
        semanticLabel: widget.saved
            ? context.l10n.uiBUnsave
            : context.l10n.reelsSave,
      ),
  ];

  Widget _inlineActions(BuildContext context, bool sponsored) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s4,
        AppSpaceTokens.s2,
        AppSpaceTokens.s4,
        0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Wrap(
              children: <Widget>[
                MediaAction(
                  kind: MediaActionKind.like,
                  active: widget.liked,
                  count: widget.likeCount,
                  onPressed: widget.onLike,
                  semanticLabel: widget.liked
                      ? context.l10n.reelsUnlike
                      : context.l10n.reelsLike,
                ),
                MediaAction(
                  kind: MediaActionKind.comment,
                  count: widget.commentCount,
                  onPressed: widget.onComment,
                  semanticLabel: context.l10n.reelsComment,
                ),
                if (!sponsored && widget.onRepost != null)
                  MediaAction(
                    kind: MediaActionKind.repost,
                    active: widget.reposted,
                    count: widget.repostCount,
                    onPressed: widget.onRepost,
                    semanticLabel: widget.reposted
                        ? context.l10n.reelsRemoveRepost
                        : context.l10n.reelsRepost,
                  ),
                MediaAction(
                  kind: MediaActionKind.share,
                  count: widget.shareCount,
                  onPressed: widget.onShare,
                  semanticLabel: context.l10n.vaultShare,
                ),
              ],
            ),
          ),
          ..._endActions(context),
        ],
      ),
    );
  }

  Widget _likes(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      FeedPost.sideMargin,
      AppSpaceTokens.s4,
      FeedPost.sideMargin,
      AppSpaceTokens.s4,
    ),
    child: Text(
      widget.likedLine!,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: context.appType.name.copyWith(
        color: context.appColors.textPrimary,
      ),
    ),
  );

  Widget _priceRow(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        FeedPost.sideMargin,
        AppSpaceTokens.s4,
        FeedPost.sideMargin,
        AppSpaceTokens.s8,
      ),
      child: Wrap(
        spacing: AppSpaceTokens.s8,
        runSpacing: AppSpaceTokens.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            widget.price!,
            style: type.price.copyWith(
              color: colors.textPrimary,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          if (widget.convertedLine != null)
            Text(
              widget.convertedLine!,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          if (widget.fitsYouLabel != null)
            AppBadge(label: widget.fitsYouLabel!, kind: AppBadgeKind.fitsYou),
        ],
      ),
    );
  }

  Widget _caption(BuildContext context) {
    final colors = context.appColors;
    final style = context.appType.body.copyWith(color: colors.textPrimary);
    // The author's name leads the caption in semibold, as on Instagram; the
    // words stay the same.
    final lead = TextSpan(
      text: '${widget.authorName} ',
      style: context.appType.name.copyWith(color: colors.textPrimary),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            style: style,
            children: <InlineSpan>[
              lead,
              TextSpan(text: widget.caption),
            ],
          ),
          maxLines: 2,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        final direction = contentDirection(widget.caption);
        if (!overflows || _expanded) {
          return Text.rich(
            TextSpan(
              style: style,
              children: <InlineSpan>[
                lead,
                TextSpan(text: widget.caption),
              ],
            ),
            textDirection: direction,
          );
        }
        final prefix = lead.text!.length;
        final cut =
            (painter
                        .getPositionForOffset(
                          Offset(constraints.maxWidth - 56, painter.height - 4),
                        )
                        .offset -
                    prefix)
                .clamp(0, widget.caption.length);
        return GestureDetector(
          onTap: () => setState(() => _expanded = true),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Text.rich(
              textDirection: direction,
              TextSpan(
                children: <InlineSpan>[
                  lead,
                  TextSpan(
                    text: '${widget.caption.substring(0, cut).trimRight()}… ',
                  ),
                  TextSpan(
                    text: widget.moreLabel ?? context.l10n.homeCaptionMore,
                    style: style.copyWith(color: colors.textSecondary),
                  ),
                ],
              ),
              style: style,
              maxLines: 2,
              overflow: TextOverflow.clip,
            ),
          ),
        );
      },
    );
  }
}
