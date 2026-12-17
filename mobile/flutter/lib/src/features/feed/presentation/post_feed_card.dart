import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/reference_repository.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/adaptive/top_toast.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/price_conversion.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/ads/presentation/ad_tracking.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart'
    show showPostComments;
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/front_photo_prompt.dart';
import 'package:apparule/src/features/feed/presentation/garment_length_prompt.dart';
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:apparule/src/features/feed/presentation/post_engagement_overlay.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/feed/presentation/post_share_actions.dart'
    show sharePostLink, toggleSaveWithFirstSaveToast;
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/models/presentation/model_tag_chips.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show openPost;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The ring a designer's avatar wears: Unseen for a live or unseen story,
/// Seen for a seen one, none when there is no story.
StoryRingKind storyRingOf(String username, List<StoryTrayEntry> tray) {
  for (final entry in tray) {
    if (entry.username != username) continue;
    return switch (entry.kind) {
      StoryTrayKind.live || StoryTrayKind.unseen => StoryRingKind.unseen,
      _ => StoryRingKind.seen,
    };
  }
  return StoryRingKind.none;
}

/// "19 hours ago", "2 days ago": the age line under a card.
String postAgeLabel(BuildContext context, WidgetRef ref, DateTime at) {
  final l10n = context.l10n;
  final elapsed = ref.read(clockProvider)().difference(at);
  if (elapsed.inMinutes < 1) return l10n.homeAgoNow;
  if (elapsed.inHours < 1) return l10n.homeAgoMinutes(elapsed.inMinutes);
  if (elapsed.inDays < 1) return l10n.homeAgoHours(elapsed.inHours);
  if (elapsed.inDays < 7) return l10n.homeAgoDays(elapsed.inDays);
  if (elapsed.inDays < 30) return l10n.homeAgoWeeks(elapsed.inDays ~/ 7);
  return formatDayMonth(at);
}

/// A post as the Figma `Feed Post` card, shared by Home and Post Detail.
class PostFeedCard extends ConsumerStatefulWidget {
  const PostFeedCard({
    required this.post,
    required this.ring,
    this.repostedBy,
    this.onRequest,
    this.onAuthorBlocked,
    this.onDeleted,
    this.part = FeedPostPart.full,
    this.ad,
    this.opensDetail = true,
    super.key,
  });

  /// A tap on the picture opens Post Detail (off on Post Detail itself); a
  /// Reel's picture always opens the Reels player.
  final bool opensDetail;

  /// Set on a sponsored card: what the engine served with it. The card draws
  /// the Sponsored chip and the call to action, its menu is the Ad Menu, and
  /// it reports its impression and click.
  final ServedAd? ad;

  /// Which part of the card is drawn (the expanded Post Detail splits it).
  final FeedPostPart part;

  /// Adds Request This Outfit to the post's ⋯ sheet.
  final VoidCallback? onRequest;

  /// Runs once the author was blocked from the ⋯ sheet's report (a screen
  /// that is only this post leaves; a list drops it through the post-block
  /// step).
  final VoidCallback? onAuthorBlocked;

  /// Runs once the author deleted this post from the ⋯ sheet (a screen that
  /// is only this post leaves; a list drops it through the delete fan-out).
  final VoidCallback? onDeleted;

  final Post post;
  final String? repostedBy;
  final StoryRingKind ring;

  @override
  ConsumerState<PostFeedCard> createState() => _PostFeedCardState();
}

class _PostFeedCardState extends ConsumerState<PostFeedCard> {
  int _page = 0;
  bool _hidden = false;

  /// A tap on the repost button: phones toggle it at once; medium and
  /// expanded windows ask on the Repost card first and answer with a toast
  /// at the top centre.
  Future<void> _repost(Post post) async {
    final engagement = ref.read(engagementActionsProvider.notifier);
    if (context.windowClass.isCompact) {
      await runAction(
        context,
        () => engagement.setReposted(widget.post, on: !post.reposted),
      );
      return;
    }
    final chosen = await showRepostSheet(
      context,
      subjectId: post.id,
      reposted: post.reposted,
    );
    if (!chosen || !mounted) return;
    final l10n = context.l10n;
    try {
      await engagement.setReposted(widget.post, on: !post.reposted);
      if (!mounted) return;
      showTopToast(
        context,
        message: post.reposted
            ? l10n.repostRemovedToast
            : l10n.reelsRepostedToast,
        kind: post.reposted ? ToastKind.info : ToastKind.success,
      );
    } on Object {
      if (mounted) {
        showTopToast(
          context,
          message: l10n.repostFailedToast,
          kind: ToastKind.error,
        );
      }
    }
  }

  /// The comments sheet: the count the card shows is noted first, so a
  /// comment posted there ticks it up here at once.
  void _openComments(Post raw) {
    ref.read(postEngagementOverlayProvider.notifier).noteCommentBase(raw);
    unawaited(showPostComments(context, raw.id));
  }

  /// Delete Post, once the author confirmed: the post leaves every list, or
  /// the failure is toasted and the post stays. The messenger and the screen's
  /// own callback are held first, because the card unmounts with its list row.
  Future<void> _deletePost(Post post) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final onDeleted = widget.onDeleted;
    final deleted = await runAction(
      context,
      () => ref.read(engagementActionsProvider.notifier).deletePost(post.id),
      failureText: l10n.postDeleteFailed,
    );
    if (!deleted) return;
    showAppToastOn(messenger, l10n.postDeleteDone, kind: ToastKind.success);
    onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final l10n = context.l10n;
    final local = ref.watch(
      postEngagementOverlayProvider.select((m) => m[widget.post.id]),
    );
    final post = local?.applyTo(widget.post) ?? widget.post;
    final ad = widget.ad;
    final viewer = ref.watch(signedInViewerProvider).value;
    final own =
        viewer != null &&
        viewer.canAdvertise &&
        viewer.owns(post.designer.username);
    // Boost Post only where the server said this session that ads are on,
    // and never in a store build that may not sell promotion.
    final canBoost =
        own &&
        ref.capabilityAllows(Capability.adsMedia) &&
        ref.capabilityAllows(Capability.buyPromotion);
    final city = ref
        .watch(designerLocalityProvider(post.designer.username))
        .value;
    final fits = ref.watch(feedFitDetailProvider).value;
    final converted = post.basePriceCents == null
        ? null
        : convertedCompact(
            post.basePriceCents!,
            from: post.currency,
            to: ref.watch(viewerCurrencyProvider),
            rates: ref.watch(fxRatesProvider).value,
          );
    final card = FeedPost(
      kind: ad == null ? FeedPostKind.organic : FeedPostKind.sponsored,
      ctaLabel: ad == null ? null : adCtaLabel(ad.cta, context.l10n),
      onCta: ad == null
          ? null
          : () {
              reportAdClick(ref, ad.serveId);
              _openAd(ad, post);
            },
      onSponsored: ad == null
          ? null
          : () => unawaited(
              showAdWhy(
                context,
                serveId: ad.serveId,
                ad: ad,
                onHidden: () => setState(() => _hidden = true),
              ),
            ),
      part: widget.part,
      authorName: post.designer.displayName,
      authorSubtitle: city == null
          ? l10n.feedMadeToMeasure
          : l10n.homeAuthorSubtitle(city),
      authorImage: seedMediaImageOrNull(
        post.designer.avatarUrl,
        width: ImageWidth.avatar,
      ),
      ring: widget.ring,
      repostedBy: widget.repostedBy != null
          ? l10n.homeRepostedBy(widget.repostedBy!)
          : (post.reposted ? l10n.homeRepostedByYou : null),
      media: PostCarousel(
        media: post.media,
        onPage: (page) => setState(() => _page = page),
      ),
      mediaCount: post.media.length,
      mediaIndex: _page,
      caption: post.caption,
      age: postAgeLabel(context, ref, post.createdAt),
      price: postPriceLabel(l10n, post),
      convertedLine: converted == null ? null : l10n.feedPriceAbout(converted),
      fitsYouLabel: fits == null ? null : l10n.feedFitTitle,
      commentsLabel: post.commentCount == 0
          ? null
          : l10n.homeViewAllComments(formatCount(post.commentCount)),
      liked: post.liked,
      saved: post.saved,
      likeCount: formatCount(post.likeCount),
      commentCount: formatCount(post.commentCount),
      reposted: post.reposted,
      repostCount: formatCount(post.repostCount),
      shareCount: formatCount(post.shareCount),
      moreLabel: l10n.homeCaptionMore,
      onAuthor: () => PublicProfileRoute(
        username: post.designer.username,
      ).push<void>(context),
      onMenu: () => unawaited(
        ad == null
            ? showPostOptionsSheet(
                context,
                postId: post.id,
                authorUsername: post.designer.username,
                authorName: post.designer.displayName,
                onRequest:
                    widget.onRequest ??
                    () => unawaited(
                      RequestRoute(postId: post.id).push<void>(context),
                    ),
                onEditTags:
                    viewer != null && viewer.owns(post.designer.username)
                    ? () => unawaited(editPostModelTags(context, ref, post))
                    : null,
                onBoost: canBoost
                    ? () => unawaited(showBoostSheet(context, postId: post.id))
                    : null,
                onNotInterested: () =>
                    unawaited(hidePostNotInterested(context, ref, post.id)),
                onDelete: viewer != null && viewer.owns(post.designer.username)
                    ? () => unawaited(_deletePost(post))
                    : null,
              ).then((blocked) {
                if (blocked) widget.onAuthorBlocked?.call();
              })
            : showAdMenu(
                context,
                serveId: ad.serveId,
                ad: ad,
                onHidden: () => setState(() => _hidden = true),
              ),
      ),
      onLike: () => unawaited(
        runAction(
          context,
          () => ref
              .read(engagementActionsProvider.notifier)
              .setLiked(widget.post, on: !post.liked),
        ),
      ),
      onSave: () => unawaited(
        toggleSaveWithFirstSaveToast(
          context,
          ref,
          post: widget.post,
          wasSaved: post.saved,
        ),
      ),
      onTryOn: post.tryOnReady
          ? () => unawaited(TryOnRoute(postId: post.id).push<void>(context))
          : null,
      onRepost: () => unawaited(_repost(post)),
      onComment: () => _openComments(widget.post),
      onOpenComments: () => _openComments(widget.post),
      // A Reel opens the Reels player wherever its card is drawn, the
      // notifications pane's Post Detail too.
      onOpen: widget.opensDetail || post.reel
          ? () => unawaited(openPost(context, post))
          : null,
      onShare: () => unawaited(
        sharePostLink(
          context,
          ref,
          post.id,
          authorUsername: post.designer.username,
          authorName: post.designer.displayName,
          authorAvatar: post.designer.avatarUrl,
          authorCity: post.designer.locality,
        ).then((blocked) {
          if (blocked) widget.onAuthorBlocked?.call();
        }),
      ),
    );
    if (ad != null) {
      return AdImpressionTracker(serveId: ad.serveId, child: card);
    }
    if (widget.part == FeedPostPart.media) return card;
    final hasTags = modelTagsOf(ref, post).isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        card,
        if (hasTags) ModelTagChips(post: post),
        GarmentLengthPrompt(post: post),
        FrontPhotoPrompt(post: post),
      ],
    );
  }

  /// The call to action of a sponsored card: the look, the advertiser's
  /// profile, or a request for the look.
  void _openAd(ServedAd ad, Post post) {
    switch (ad.cta) {
      case 'view_profile':
        unawaited(
          PublicProfileRoute(
            username: ad.advertiserUsername,
          ).push<void>(context),
        );
      default:
        unawaited(PostDetailRoute(id: post.id).push<void>(context));
    }
  }
}

/// The 4:5 media of a post: one picture, or a swipeable set.
class PostCarousel extends StatelessWidget {
  const PostCarousel({required this.media, required this.onPage, super.key});

  final List<PostMedia> media;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    Widget picture(PostMedia item) => Semantics(
      image: true,
      label: item.altText,
      child: SkeletonImage(
        image: seedMediaImage(
          item.url,
          width: ImageWidth.card,
          rungs: item.rungs,
        ),
      ),
    );
    if (media.length == 1) return picture(media.first);
    return PageView(
      onPageChanged: onPage,
      children: <Widget>[for (final item in media) picture(item)],
    );
  }
}
