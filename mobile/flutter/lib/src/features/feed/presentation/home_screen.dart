import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/reel_card.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/story_tray.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_screen.dart'
    show sharePostLink, toggleSaveWithFirstSaveToast;
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Home: the Figma `Feed` frames. The header (create plus, wordmark, bell
/// with its unread dot, Following and For You tabs), the story tray and the
/// list of posts, Reels and sponsored cards, in Default, Loading, Empty and
/// Error. On iOS the list runs on behind the floating glass tab bar.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  FeedTab _tab = FeedTab.following;

  @override
  void initState() {
    super.initState();
    final landing = ref.read(feedLandingTabProvider);
    if (landing != null) {
      _tab = landing == FeedTab.forYou ? FeedTab.forYou : FeedTab.following;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(feedLandingTabProvider.notifier).clear(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final unread = ref.watch(homeUnreadNotificationsProvider).value ?? false;
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppHeader(
              style: AppHeaderStyle.home,
              leading: AppIconButton(
                icon: AppIcons.plus,
                size: AppIconButtonSize.l,
                style: AppIconButtonStyle.bare,
                semanticLabel: l10n.homeCreateLabel,
                onPressed: () => unawaited(showCreateChooser(context)),
              ),
              center: const BrandWordmark(height: 20),
              trailing: AppIconButton(
                icon: AppIcons.bell,
                size: AppIconButtonSize.l,
                style: AppIconButtonStyle.bare,
                unreadDot: unread,
                semanticLabel: l10n.feedNotificationsLabel,
                onPressed: () => const NotificationsRoute().push<void>(context),
              ),
              bottom: AppFeedTabs<FeedTab>(
                tabs: <(FeedTab, String)>[
                  (FeedTab.following, l10n.feedTabFollowing),
                  (FeedTab.forYou, l10n.feedTabForYou),
                ],
                selected: _tab,
                onChanged: (tab) => setState(() => _tab = tab),
              ),
            ),
            Expanded(
              child: _HomeList(key: ValueKey<FeedTab>(_tab), tab: _tab),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeList extends ConsumerWidget {
  const _HomeList({required this.tab, super.key});

  final FeedTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final feed = ref.watch(homeFeedListProvider(tab));
    final trayEntries = ref.watch(homeStoryTrayProvider).value;
    final tray = <StoryTrayEntry>[...?trayEntries];
    final items = tray
        .map(
          (e) => StoryTrayItem(
            id: e.username,
            name: e.displayName,
            label: e.kind == StoryTrayKind.own ? l10n.homeStoryYours : null,
            image: seedMediaImageOrNull(e.avatarAsset),
            kind: switch (e.kind) {
              StoryTrayKind.live => StoryRingKind.live,
              StoryTrayKind.own => StoryRingKind.ownAdd,
              StoryTrayKind.unseen => StoryRingKind.unseen,
              StoryTrayKind.seen => StoryRingKind.seen,
            },
          ),
        )
        .toList();

    Widget trayWidget(StoryTrayState state) => StoryTray(
      items: items,
      state: state,
      emptyHint: l10n.homeStoriesEmptyHint,
      onOpen: (item) => _openStory(context, tray, item),
    );

    // Value-preserving switch: a refresh or an engagement fan-out reloads
    // with the previous list, which stays on screen.
    return switch (feed) {
      AsyncValue(:final value?) when value.items.isEmpty => ListView(
        children: <Widget>[
          trayWidget(StoryTrayState.empty),
          Padding(
            padding: const EdgeInsets.only(top: 76, left: 16, right: 16),
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.users,
              title: l10n.homeEmptyTitle,
              body: l10n.homeEmptyBody,
              actionLabel: l10n.homeFindDesigners,
              onAction: () => const ExploreRoute().go(context),
            ),
          ),
        ],
      ),
      AsyncValue(:final value?) => GradientRefreshSpinner(
        onRefresh: () => runAction(
          context,
          ref.read(homeFeedListProvider(tab).notifier).refresh,
        ),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: value.items.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) return trayWidget(StoryTrayState.defaultState);
            final entry = index - 1;
            if (entry >= value.items.length - 2 && value.hasMore) {
              unawaited(
                ref.read(homeFeedListProvider(tab).notifier).loadMore(),
              );
            }
            return _FeedCard(item: value.items[entry], tray: tray);
          },
        ),
      ),
      AsyncError() => ListView(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 106, left: 16, right: 16),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: LucideIcons.circleAlert,
              title: l10n.homeErrorTitle,
              body: l10n.homeErrorBody,
              actionLabel: l10n.homeTryAgain,
              onAction: () => ref.invalidate(homeFeedListProvider(tab)),
            ),
          ),
        ],
      ),
      _ => ListView(
        physics: const NeverScrollableScrollPhysics(),
        children: <Widget>[
          trayWidget(StoryTrayState.loading),
          const SkeletonRow(kind: SkeletonRowKind.feedPost),
        ],
      ),
    };
  }

  void _openStory(
    BuildContext context,
    List<StoryTrayEntry> tray,
    StoryTrayItem item,
  ) {
    final entry = tray.firstWhere((e) => e.username == item.id);
    switch (entry.kind) {
      case StoryTrayKind.live:
        final stream = entry.liveStreamId;
        if (stream != null) {
          unawaited(LiveViewerRoute(id: stream).push<void>(context));
        }
      case StoryTrayKind.own:
        unawaited(const StoryCreatorRoute().push<void>(context));
      case StoryTrayKind.unseen:
      case StoryTrayKind.seen:
        unawaited(
          StoryViewerRoute(username: entry.username).push<void>(context),
        );
    }
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.item, required this.tray});

  final FeedItem item;
  final List<StoryTrayEntry> tray;

  @override
  Widget build(BuildContext context) => switch (item) {
    FeedPostItem(:final post, :final repostedBy) => _PostCard(
      key: ValueKey<String>('post-${post.id}'),
      post: post,
      repostedBy: repostedBy,
      ring: _ringOf(post.designer.username, tray),
    ),
    FeedReelItem(:final reel, :final repostedBy) => _ReelFeedCard(
      key: ValueKey<String>('reel-${reel.id}'),
      reel: reel,
      repostedBy: repostedBy,
      ring: _ringOf(reel.designer, tray),
    ),
    FeedSponsoredItem(:final campaignId) => _SponsoredCard(
      key: ValueKey<String>('ad-$campaignId'),
      campaignId: campaignId,
    ),
  };
}

StoryRingKind _ringOf(String username, List<StoryTrayEntry> tray) {
  for (final entry in tray) {
    if (entry.username != username) continue;
    return switch (entry.kind) {
      StoryTrayKind.live || StoryTrayKind.unseen => StoryRingKind.unseen,
      _ => StoryRingKind.seen,
    };
  }
  return StoryRingKind.seen;
}

/// "19 hours ago", "2 days ago": the age line under a card.
String _ago(BuildContext context, WidgetRef ref, DateTime at) {
  final l10n = context.l10n;
  final elapsed = ref.read(clockProvider)().difference(at);
  if (elapsed.inMinutes < 1) return l10n.homeAgoNow;
  if (elapsed.inHours < 1) return l10n.homeAgoMinutes(elapsed.inMinutes);
  if (elapsed.inDays < 1) return l10n.homeAgoHours(elapsed.inHours);
  if (elapsed.inDays < 7) return l10n.homeAgoDays(elapsed.inDays);
  if (elapsed.inDays < 30) return l10n.homeAgoWeeks(elapsed.inDays ~/ 7);
  return formatDayMonth(at);
}

class _PostCard extends ConsumerStatefulWidget {
  const _PostCard({
    required this.post,
    required this.ring,
    this.repostedBy,
    super.key,
  });

  final Post post;
  final String? repostedBy;
  final StoryRingKind ring;

  @override
  ConsumerState<_PostCard> createState() => _PostCardState();
}

class _PostCardState extends ConsumerState<_PostCard> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final post = widget.post;
    final city = ref
        .watch(designerLocalityProvider(post.designer.username))
        .value;
    final fits = ref.watch(feedFitDetailProvider).value;
    return FeedPost(
      authorName: post.designer.displayName,
      authorSubtitle: city == null
          ? l10n.feedMadeToMeasure
          : l10n.homeAuthorSubtitle(city),
      authorImage: seedMediaImageOrNull(post.designer.avatarUrl),
      ring: widget.ring,
      repostedBy: widget.repostedBy == null
          ? null
          : l10n.homeRepostedBy(widget.repostedBy!),
      media: _Carousel(
        media: post.media,
        onPage: (page) => setState(() => _page = page),
      ),
      mediaCount: post.media.length,
      mediaIndex: _page,
      caption: post.caption,
      age: _ago(context, ref, post.createdAt),
      price: postPriceLabel(l10n, post),
      fitsYouLabel: fits == null ? null : l10n.feedFitTitle,
      commentsLabel: post.commentCount == 0
          ? null
          : l10n.homeViewAllComments(formatCount(post.commentCount)),
      liked: post.liked,
      saved: post.saved,
      likeCount: formatCount(post.likeCount),
      commentCount: formatCount(post.commentCount),
      moreLabel: l10n.homeCaptionMore,
      onAuthor: () => PublicProfileRoute(
        username: post.designer.username,
      ).push<void>(context),
      onMenu: () => unawaited(showPostOptionsSheet(context, postId: post.id)),
      onLike: () => unawaited(
        runAction(
          context,
          () =>
              ref.read(engagementActionsProvider.notifier).toggleLike(post.id),
        ),
      ),
      onSave: () => unawaited(
        toggleSaveWithFirstSaveToast(
          context,
          ref,
          postId: post.id,
          wasSaved: post.saved,
        ),
      ),
      onComment: () => PostCommentsRoute(id: post.id).push<void>(context),
      onOpenComments: () => PostCommentsRoute(id: post.id).push<void>(context),
      onShare: () => unawaited(sharePostLink(context, ref, post.id)),
    );
  }
}

/// The 4:5 media of a post: one picture, or a swipeable set.
class _Carousel extends StatelessWidget {
  const _Carousel({required this.media, required this.onPage});

  final List<PostMedia> media;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    Widget picture(PostMedia item) => Semantics(
      image: true,
      label: item.altText,
      child: Image(
        image: seedMediaImage(item.url),
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        excludeFromSemantics: true,
      ),
    );
    if (media.length == 1) return picture(media.first);
    return PageView(
      onPageChanged: onPage,
      children: <Widget>[for (final item in media) picture(item)],
    );
  }
}

class _ReelFeedCard extends ConsumerStatefulWidget {
  const _ReelFeedCard({
    required this.reel,
    required this.ring,
    this.repostedBy,
    super.key,
  });

  final Reel reel;
  final String? repostedBy;
  final StoryRingKind ring;

  @override
  ConsumerState<_ReelFeedCard> createState() => _ReelFeedCardState();
}

class _ReelFeedCardState extends ConsumerState<_ReelFeedCard> {
  late Reel _reel = widget.reel;

  @override
  void didUpdateWidget(_ReelFeedCard old) {
    super.didUpdateWidget(old);
    if (old.reel != widget.reel) _reel = widget.reel;
  }

  Future<void> _toggle(
    Future<Reel> Function(ReelRepository repository) call,
  ) async {
    final updated = await call(ref.read(reelRepositoryProvider));
    if (mounted) setState(() => _reel = updated);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final reel = _reel;
    final city = ref.watch(designerLocalityProvider(reel.designer)).value;
    return FeedPost(
      authorName: reel.displayName,
      authorSubtitle: city == null
          ? l10n.feedMadeToMeasure
          : l10n.homeAuthorSubtitle(city),
      authorImage: seedMediaImageOrNull(reel.avatarAsset),
      ring: widget.ring,
      repostedBy: widget.repostedBy == null
          ? null
          : l10n.homeRepostedBy(widget.repostedBy!),
      doubleTapToLike: false,
      media: ReelCard(
        video: Image(
          image: seedMediaImage(reel.posterAsset),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
        duration: Duration(milliseconds: reel.durationMs),
        onTap: () => const ReelsRoute().go(context),
      ),
      caption: reel.caption,
      age: _ago(context, ref, reel.createdAt),
      liked: reel.liked,
      reposted: reel.reposted,
      likeCount: formatCount(reel.likes),
      commentCount: formatCount(reel.comments),
      repostCount: formatCount(reel.reposts),
      shareCount: formatCount(reel.shares),
      moreLabel: l10n.homeCaptionMore,
      onAuthor: () =>
          PublicProfileRoute(username: reel.designer).push<void>(context),
      onLike: () => unawaited(
        runAction(context, () => _toggle((r) => r.toggleLike(reel.id))),
      ),
      onRepost: () => unawaited(
        runAction(context, () => _toggle((r) => r.toggleRepost(reel.id))),
      ),
      onComment: () => const ReelsRoute().go(context),
      onOpenComments: () => const ReelsRoute().go(context),
    );
  }
}

class _SponsoredCard extends ConsumerWidget {
  const _SponsoredCard({required this.campaignId, super.key});

  final String campaignId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final campaign = ref.watch(feedAdCampaignProvider(campaignId)).value;
    if (campaign == null) return const SizedBox.shrink();
    final creative = campaign.creative;
    return FeedPost(
      kind: FeedPostKind.sponsored,
      authorName: campaign.name,
      authorImage: seedMediaImageOrNull(null),
      media: Image(
        image: seedMediaImage(creative.mediaAsset),
        fit: BoxFit.cover,
        excludeFromSemantics: true,
      ),
      caption: creative.headline ?? '',
      age: '',
      ctaLabel: creative.cta,
      moreLabel: context.l10n.homeCaptionMore,
      onCta: () => const ExploreRoute().go(context),
    );
  }
}
