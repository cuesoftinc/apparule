import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/state_area.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/reel_card.dart';
import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/story_tray.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/visible_fraction.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/feed_sound.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/ads/presentation/ad_tracking.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/deleted_posts.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart';
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/measurements/presentation/measure_nudge.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart'
    show viewerFollowsAnyoneProvider;
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reel_engagement.dart';
import 'package:apparule/src/features/reels/presentation/reel_playlists.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show reelLocation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Home: the Figma `Feed` frames. The header (R16: create plus on the left,
/// the wordmark centred, the notifications heart and the messages icon on
/// the right, each with its unread dot; then Following and For You tabs), the
/// story tray and the list of posts, Reels and sponsored cards, in Default,
/// Loading, Empty and Error. On iOS the list runs on behind the floating
/// glass tab bar.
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
    final ordersBadge = ref.watch(ordersTabBadgeProvider).value ?? 0;
    final unreadChats = ref.watch(messagesUnreadCountProvider).value ?? 0;
    return Scaffold(
      backgroundColor: context.appColors.bgSurface,
      body: LayoutBuilder(
        builder: (context, box) => SafeArea(
          bottom: false,
          child: TopBarHost(
            ground: context.appColors.bgSurface,
            hides: context.windowClass.isCompact,
            bar: Padding(
              // The wordmark, the story row and the posts share the feed
              // column's left edge.
              padding: EdgeInsetsDirectional.only(
                start: context.windowClass.isCompact
                    ? 0
                    : FeedPageLayout.homeColumns(
                        windowWidth: context.windowSize.width,
                        region: box.maxWidth,
                      ).left,
              ),
              child: AppHeader(
                style: AppHeaderStyle.home,
                sideSlot: AppLayoutTokens.touchTarget * 2,
                leading: context.windowClass.hasRail
                    ? null
                    : AppIconButton(
                        icon: AppIcons.plus,
                        size: AppIconButtonSize.l,
                        style: AppIconButtonStyle.bare,
                        semanticLabel: l10n.homeCreateLabel,
                        onPressed: () => unawaited(showCreateChooser(context)),
                      ),
                center: const BrandWordmark(
                  height: 26,
                  kind: BrandWordmarkKind.app,
                ),
                trailing: context.windowClass.hasRail
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          AppIconButton(
                            icon: AppIcons.heart,
                            size: AppIconButtonSize.l,
                            style: AppIconButtonStyle.bare,
                            unreadDot: unread,
                            semanticLabel: l10n.feedNotificationsLabel,
                            onPressed: () =>
                                const NotificationsRoute().push<void>(context),
                          ),
                          AppIconButton(
                            icon: AppIcons.messages,
                            size: AppIconButtonSize.l,
                            style: AppIconButtonStyle.bare,
                            unreadDot: ordersBadge > 0 || unreadChats > 0,
                            semanticLabel: ordersBadge > 0 || unreadChats > 0
                                ? l10n.homeMessagesUnreadLabel
                                : l10n.homeMessagesLabel,
                            onPressed: () =>
                                const MessagesRoute().push<void>(context),
                          ),
                        ],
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
            ),
            body: _HomeList(key: ValueKey<FeedTab>(_tab), tab: _tab),
          ),
        ),
      ),
    );
  }
}

/// The empty feed's words: For You's own, or the Following feed's, which
/// says whether the people followed have not posted or no one is followed.
EmptyStateKind _emptyFeedKind(FeedTab tab, {required bool? follows}) =>
    tab == FeedTab.forYou
    ? EmptyStateKind.forYouFeed
    : (follows ?? false)
    ? EmptyStateKind.followingFeedQuiet
    : EmptyStateKind.followingFeed;

class _HomeList extends ConsumerWidget {
  const _HomeList({required this.tab, super.key});

  final FeedTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final follows = ref.watch(viewerFollowsAnyoneProvider);
    final feed = withoutNotInterestedValue<HomeFeedPages>(
      homeFeedWithoutBlocked(
        ref.watch(homeFeedListProvider(tab)),
        ref.watch(blockedAuthorsProvider),
        deleted: ref.watch(deletedPostsProvider),
      ),
      ref.watch(notInterestedPostsProvider),
      (pages, hidden) => pages.copyWith(
        items: withoutNotInterested<FeedItem>(
          pages.items,
          hidden,
          (item) => switch (item) {
            FeedPostItem(:final post) => post.id,
            FeedReelItem(:final reel) => reel.id,
            FeedSponsoredItem() => '',
          },
        ),
      ),
    );
    final trayEntries = ref.watch(homeStoryTrayProvider).value;
    final hiddenAds = ref.watch(hiddenStoryAdsProvider);
    final tray = <StoryTrayEntry>[
      for (final e in trayEntries ?? const <StoryTrayEntry>[])
        if (e.ad == null || !hiddenAds.contains(e.ad!.serveId)) e,
    ];
    // Your Story carries the plus only where a story can be made.
    final addStory = ref.capabilityAllows(Capability.uploadsImages);
    final items = tray
        .map(
          (e) => StoryTrayItem(
            id: e.username,
            name: e.displayName,
            label: e.kind == StoryTrayKind.own
                ? l10n.homeStoryYours
                : e.ad != null
                ? l10n.homeStorySponsored
                : null,
            image: seedMediaImageOrNull(
              e.avatarAsset,
              width: ImageWidth.avatar,
            ),
            kind: switch (e.kind) {
              StoryTrayKind.live => StoryRingKind.live,
              StoryTrayKind.own => StoryRingKind.ownAdd,
              StoryTrayKind.unseen => StoryRingKind.unseen,
              StoryTrayKind.seen => StoryRingKind.seen,
            },
            addBadge: addStory,
          ),
        )
        .toList();

    Widget trayWidget(StoryTrayState state) => Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        StoryTray(
          items: items,
          state: state,
          emptyHint: (follows ?? false)
              ? l10n.homeStoriesQuietHint
              : l10n.homeStoriesEmptyHint,
          onOpen: (item) => _openStory(context, tray, item),
        ),
        const MeasureNudge(),
      ],
    );

    if (!context.windowClass.isCompact) {
      return _WideHomeList(
        tab: tab,
        feed: feed,
        tray: trayWidget,
        trayLoaded: items.isNotEmpty,
        feedCard: (item) => _FeedCard(item: item, tray: tray),
      );
    }

    // Value-preserving switch: a refresh or an engagement fan-out reloads
    // with the previous list, which stays on screen.
    return switch (feed) {
      AsyncValue(:final value?) when value.items.isEmpty => ListView(
        children: <Widget>[
          trayWidget(StoryTrayState.empty),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              top: 76,
              start: AppLayoutTokens.pageMargin,
              end: AppLayoutTokens.pageMargin,
            ),
            child: EmptyState(
              kind: _emptyFeedKind(tab, follows: follows),
              onCta: () => const ExploreRoute().go(context),
            ),
          ),
        ],
      ),
      AsyncValue(:final value?) => PagedListView<FeedItem>(
        state: value,
        screenInsets: false,
        systemPadding: true,
        header: trayWidget(StoryTrayState.defaultState),
        onRefresh: () => runAction(
          context,
          ref.read(homeFeedListProvider(tab).notifier).refresh,
        ),
        onLoadMore: () =>
            unawaited(ref.read(homeFeedListProvider(tab).notifier).loadMore()),
        onRetry: () =>
            unawaited(ref.read(homeFeedListProvider(tab).notifier).retry()),
        skeleton: const SkeletonRow(kind: SkeletonRowKind.feedPost),
        itemBuilder: (context, item, index) =>
            _FeedCard(item: item, tray: tray),
      ),
      AsyncError() => ListView(
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.only(
              top: 106,
              start: AppLayoutTokens.pageMargin,
              end: AppLayoutTokens.pageMargin,
            ),
            child: StateMessage(
              kind: StateMessageKind.error,
              icon: AppIcons.alertCircle,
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
        // Nothing of theirs is up: the create flow, never an empty viewer.
        unawaited(
          entry.hasStory
              ? const OwnStoryRoute().push<void>(context)
              : const StoryCreatorRoute().push<void>(context),
        );
      case StoryTrayKind.unseen:
      case StoryTrayKind.seen:
        unawaited(
          StoryViewerRoute(username: entry.username).push<void>(context),
        );
    }
  }
}

/// Home on a medium or expanded window (C84): the story tray across the
/// page and the feed as ONE column at the web card width (C121).
/// Loading mirrors the column (the loaded rings stay above the loading
/// cards); Empty and Error sit centred in the room under the tray.
class _WideHomeList extends ConsumerWidget {
  const _WideHomeList({
    required this.tab,
    required this.feed,
    required this.tray,
    required this.trayLoaded,
    required this.feedCard,
  });

  final FeedTab tab;
  final AsyncValue<HomeFeedPages> feed;
  final Widget Function(StoryTrayState state) tray;
  final bool trayLoaded;
  final Widget Function(FeedItem item) feedCard;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final follows = ref.watch(viewerFollowsAnyoneProvider);
    Widget trayRow(StoryTrayState state) => tray(state);
    Widget centred(Widget child) => SingleChildScrollView(
      padding: const EdgeInsets.all(AppLayoutTokens.pageMargin),
      child: child,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // The feed is a stream: ONE column at the web card width, the web's
        // side column beside it from 1024 (C121).
        final columns = FeedPageLayout.homeColumns(
          windowWidth: context.windowSize.width,
          region: constraints.maxWidth,
        );
        Widget row(Widget card, {required bool first}) => Padding(
          padding: EdgeInsets.only(
            top: first ? AppSpaceTokens.s8 : FeedPageLayout.rowGap,
          ),
          child: card,
        );

        final body = switch (feed) {
          AsyncValue(:final value?) when value.items.isEmpty =>
            AdaptiveStateArea(
              header: trayRow(StoryTrayState.empty),
              child: centred(
                EmptyState(
                  kind: _emptyFeedKind(tab, follows: follows),
                  onCta: () => const ExploreRoute().go(context),
                ),
              ),
            ),
          AsyncValue(:final value?) => PagedListView<FeedItem>(
            state: value,
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
            header: trayRow(StoryTrayState.defaultState),
            onRefresh: () => runAction(
              context,
              ref.read(homeFeedListProvider(tab).notifier).refresh,
            ),
            onLoadMore: () => unawaited(
              ref.read(homeFeedListProvider(tab).notifier).loadMore(),
            ),
            onRetry: () =>
                unawaited(ref.read(homeFeedListProvider(tab).notifier).retry()),
            skeleton: const SkeletonRow(kind: SkeletonRowKind.feedPost),
            itemBuilder: (context, item, index) =>
                row(feedCard(item), first: index == 0),
          ),
          AsyncError() => AdaptiveStateArea(
            child: centred(
              StateMessage(
                kind: StateMessageKind.error,
                icon: AppIcons.alertCircle,
                title: l10n.homeErrorTitle,
                body: l10n.homeErrorBody,
                actionLabel: l10n.homeTryAgain,
                onAction: () => ref.invalidate(homeFeedListProvider(tab)),
              ),
            ),
          ),
          _ => ListView(
            physics: const NeverScrollableScrollPhysics(),
            children: <Widget>[
              // The loaded rings stay above the loading cards.
              trayRow(
                trayLoaded
                    ? StoryTrayState.defaultState
                    : StoryTrayState.loading,
              ),
              for (var r = 0; r < 2; r++)
                row(
                  const SkeletonRow(kind: SkeletonRowKind.feedPost),
                  first: r == 0,
                ),
            ],
          ),
        };
        return Padding(
          padding: EdgeInsetsDirectional.only(start: columns.left),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(width: columns.feed, child: body),
              if (columns.hasSide) ...<Widget>[
                SizedBox(width: columns.gap),
                SizedBox(
                  width: columns.side,
                  child: HomeSideColumn(hideFreshness: feed.hasError),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _FeedCard extends StatelessWidget {
  const _FeedCard({required this.item, required this.tray});

  final FeedItem item;
  final List<StoryTrayEntry> tray;

  @override
  Widget build(BuildContext context) => switch (item) {
    FeedPostItem(:final post, :final repostedBy) => PostFeedCard(
      key: ValueKey<String>('post-${post.id}'),
      post: post,
      repostedBy: repostedBy,
      ring: storyRingOf(post.designer.username, tray),
    ),
    FeedReelItem(:final reel, :final repostedBy) => _ReelFeedCard(
      key: ValueKey<String>('reel-${reel.id}'),
      reel: reel,
      repostedBy: repostedBy,
      ring: storyRingOf(reel.designer, tray),
    ),
    FeedSponsoredItem(:final campaignId, :final post?, :final ad?)
        when ad.kind == 'promoted_post' =>
      PostFeedCard(
        key: ValueKey<String>('ad-$campaignId'),
        post: post,
        ad: ad,
        ring: storyRingOf(post.designer.username, tray),
      ),
    FeedSponsoredItem(:final campaignId, :final reel?, :final ad?)
        when ad.kind == 'promoted_post' =>
      _ReelFeedCard(
        key: ValueKey<String>('ad-$campaignId'),
        reel: reel,
        ad: ad,
        ring: storyRingOf(reel.designer, tray),
      ),
    FeedSponsoredItem(:final ad?) when ad.kind != 'promoted_post' =>
      const SizedBox.shrink(),
    FeedSponsoredItem(:final campaignId) => _SponsoredCard(
      key: ValueKey<String>('ad-$campaignId'),
      campaignId: campaignId,
    ),
  };
}

class _ReelFeedCard extends ConsumerStatefulWidget {
  const _ReelFeedCard({
    required this.reel,
    required this.ring,
    this.repostedBy,
    this.ad,
    super.key,
  });

  final Reel reel;

  /// Set on a sponsored Reel: what the engine served with it.
  final ServedAd? ad;
  final String? repostedBy;
  final StoryRingKind ring;

  @override
  ConsumerState<_ReelFeedCard> createState() => _ReelFeedCardState();
}

class _ReelFeedCardState extends ConsumerState<_ReelFeedCard> {
  bool _hidden = false;

  @override
  Widget build(BuildContext context) {
    if (_hidden) return const SizedBox.shrink();
    final l10n = context.l10n;
    final muted = ref.watch(feedSoundProvider) ?? true;
    final reel = ReelEngagement.over(
      widget.reel,
      ref.watch(reelEngagementProvider.select((m) => m[widget.reel.id])),
    );
    final playlist = ReelPlaylists.of(
      reel,
      ref.watch(reelPlaylistsProvider.select((m) => m[reel.id])),
    );
    final ad = widget.ad;
    final city = ref.watch(designerLocalityProvider(reel.designer)).value;
    void hide() => setState(() => _hidden = true);
    final card = FeedPost(
      kind: ad == null ? FeedPostKind.organic : FeedPostKind.sponsored,
      ctaLabel: ad == null ? null : adCtaLabel(ad.cta, context.l10n),
      onCta: ad == null
          ? null
          : () {
              reportAdClick(ref, ad.serveId);
              if (ad.cta == 'view_profile') {
                unawaited(
                  PublicProfileRoute(
                    username: ad.advertiserUsername,
                  ).push<void>(context),
                );
              } else {
                unawaited(context.push<void>(reelLocation(reel.id)));
              }
            },
      onSponsored: ad == null
          ? null
          : () => unawaited(
              showAdWhy(context, serveId: ad.serveId, ad: ad, onHidden: hide),
            ),
      onMenu: ad == null
          ? null
          : () => unawaited(
              showAdMenu(context, serveId: ad.serveId, ad: ad, onHidden: hide),
            ),
      authorName: reel.displayName,
      authorSubtitle: city == null
          ? l10n.feedMadeToMeasure
          : l10n.homeAuthorSubtitle(city),
      authorImage: seedMediaImageOrNull(
        reel.avatarAsset,
        width: ImageWidth.avatar,
      ),
      ring: widget.ring,
      repostedBy: widget.repostedBy == null
          ? null
          : l10n.homeRepostedBy(widget.repostedBy!),
      doubleTapToLike: false,
      media: VisibleFraction(
        builder: (context, fraction) => ReelCard(
          video: ReelVideo(
            poster: seedMediaImage(reel.posterAsset, width: ImageWidth.card),
            url: playlist.url,
            staleAt: playlist.staleAt,
            onRefresh: () =>
                ref.read(reelPlaylistsProvider.notifier).refresh(reel.id),
            play: fraction >= feedVideoPlaysFrom,
            muted: muted,
            priority: fraction,
            playLabel: l10n.reelsVideoPlay,
            retryLabel: l10n.reelsVideoRetry,
          ),
          duration: Duration(milliseconds: reel.durationMs),
          state: muted ? ReelCardState.muted : ReelCardState.playing,
          onToggleSound: playlist.url == null
              ? null
              : () => ref
                    .read(feedSoundProvider.notifier)
                    .setMuted(muted: !muted),
          onTap: () => context.push<void>(reelLocation(reel.id)),
        ),
      ),
      caption: reel.caption,
      age: postAgeLabel(context, ref, reel.createdAt),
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
        runAction(
          context,
          () => ref
              .read(reelEngagementProvider.notifier)
              .setLiked(widget.reel, on: !reel.liked),
        ),
      ),
      onRepost: () => unawaited(
        runAction(
          context,
          () => ref
              .read(reelEngagementProvider.notifier)
              .setReposted(widget.reel, on: !reel.reposted),
        ),
      ),
      onComment: () => context.push<void>(reelLocation(reel.id)),
      onOpenComments: () => context.push<void>(reelLocation(reel.id)),
    );
    return ad == null
        ? card
        : AdImpressionTracker(serveId: ad.serveId, child: card);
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
      media: Image(
        image: seedMediaImage(creative.mediaAsset, width: ImageWidth.card),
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
