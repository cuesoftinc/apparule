import 'dart:async' show unawaited;
import 'dart:math' show min;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/signed_in_username.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_rail.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/caught_up_divider.dart';
import 'package:apparule/src/core/ui/double_tap_like.dart';
import 'package:apparule/src/core/ui/edge_resist_physics.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_rail_item.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/video_plate.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/first_save_flag.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/story_rail_entry.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart'
    show showPostComments;
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/feed_plate_providers.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_labels.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// MI-6 page size — web `FEED_PAGE_SIZE` parity.
const int feedPageSize = 4;

/// The 48h freshness window shared by MI-6's caught-up boundary and
/// MI-8's story rings (design.md §4; the fake's `storyFreshWindow` reads
/// the same value from the seed side).
const Duration _freshWindow = Duration(hours: 48);

/// C2 — the home feed in the Figma `Feed` frame: the Following, For You and
/// Runways tabs over full-bleed look plates, one look per page. A still
/// photo stands in for the video plate until video ships; a look with
/// several photos swipes through them and the 3 px track follows the page.
class HomeFeedScreen extends ConsumerStatefulWidget {
  const HomeFeedScreen({super.key});

  @override
  ConsumerState<HomeFeedScreen> createState() => _HomeFeedScreenState();
}

class _HomeFeedScreenState extends ConsumerState<HomeFeedScreen> {
  late FeedTab _tab;

  @override
  void initState() {
    super.initState();
    final landing = ref.read(feedLandingTabProvider);
    _tab = landing ?? FeedTab.forYou;
    if (landing != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => ref.read(feedLandingTabProvider.notifier).clear(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(feedLandingTabProvider, (_, tab) {
      if (tab == null) return;
      setState(() => _tab = tab);
      ref.read(feedLandingTabProvider.notifier).clear();
    });
    final l10n = context.l10n;
    final colors = Theme.of(context).extension<AppColors>()!;

    return Scaffold(
      backgroundColor: colors.bgGround,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 48,
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  AppFeedTabs<FeedTab>(
                    tabs: <(FeedTab, String)>[
                      (FeedTab.following, l10n.feedTabFollowing),
                      (FeedTab.forYou, l10n.feedTabForYou),
                      (FeedTab.runways, l10n.feedTabRunways),
                    ],
                    selected: _tab,
                    onChanged: (tab) => setState(() => _tab = tab),
                  ),
                  Positioned(
                    left: AppSpaceTokens.s8,
                    child: AppIconButton(
                      icon: LucideIcons.bell,
                      plain: true,
                      semanticLabel: l10n.feedNotificationsLabel,
                      onPressed: () =>
                          const NotificationsRoute().push<void>(context),
                    ),
                  ),
                  // The send affordance lands on the Messages tab, where the
                  // order threads live beside the chats.
                  Positioned(
                    right: AppSpaceTokens.s8,
                    child: AppIconButton(
                      icon: LucideIcons.send,
                      plain: true,
                      semanticLabel: l10n.feedMessagesLabel,
                      onPressed: () => const MessagesRoute().go(context),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _tab == FeedTab.following
                  ? const _FollowingFeed()
                  : _CuratedFeed(key: ValueKey<FeedTab>(_tab), tab: _tab),
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowingFeed extends ConsumerWidget {
  const _FollowingFeed();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeFeedViewModelProvider);
    // Value-preserving switch (CLASS 2): a refresh or an engagement
    // fan-out flips the AsyncValue to loading WITH the previous value —
    // the rendered feed must survive it, never swap to the skeleton
    // mid-gesture (D28).
    return switch (state) {
      AsyncValue(:final value?) => Column(
        children: <Widget>[
          if (value.stories.isNotEmpty) _StoryRail(stories: value.stories),
          Expanded(
            child: _FeedPages(
              key: const ValueKey<FeedTab>(FeedTab.following),
              posts: value.posts,
              onRefresh: ref.read(homeFeedViewModelProvider.notifier).refresh,
              emptyKind: _EmptyKind.followGraph,
            ),
          ),
        ],
      ),
      AsyncError() => _FeedError(
        onRetry: () => ref.invalidate(homeFeedViewModelProvider),
      ),
      _ => const _PlateSkeleton(),
    };
  }
}

class _CuratedFeed extends ConsumerWidget {
  const _CuratedFeed({required this.tab, super.key});

  final FeedTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(curatedFeedViewModelProvider(tab));
    return switch (state) {
      AsyncValue(:final value?) => _FeedPages(
        posts: value,
        onRefresh: () async {
          ref.invalidate(curatedFeedViewModelProvider(tab));
          await ref.read(curatedFeedViewModelProvider(tab).future);
        },
        emptyKind: _EmptyKind.curated,
      ),
      AsyncError() => _FeedError(
        onRetry: () => ref.invalidate(curatedFeedViewModelProvider(tab)),
      ),
      _ => const _PlateSkeleton(),
    };
  }
}

class _FeedError extends StatelessWidget {
  const _FeedError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpaceTokens.s16),
        child: StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alert,
          title: l10n.homeErrorTitle,
          body: l10n.homeErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: onRetry,
        ),
      ),
    );
  }
}

/// The loading frame mirrors the loaded one: a raised plate, the four rail
/// circles on the right and the caption panel with its three lines.
class _PlateSkeleton extends StatelessWidget {
  const _PlateSkeleton();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    return ColoredBox(
      color: colors.bgRaised,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const Positioned(
            right: AppSpaceTokens.s16,
            bottom: AppVideoPlate.panelHeight + AppSpaceTokens.s16,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s16,
              children: <Widget>[
                Skeleton(kind: SkeletonKind.avatar),
                Skeleton(kind: SkeletonKind.avatar),
                Skeleton(kind: SkeletonKind.avatar),
                Skeleton(kind: SkeletonKind.avatar),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: AppVideoPlate.panelHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.bgSurface,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(radii.xl),
                ),
              ),
              child: const Padding(
                padding: EdgeInsets.all(AppSpaceTokens.s16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s12,
                  children: <Widget>[
                    SizedBox(width: 140, child: Skeleton()),
                    SizedBox(width: 276, child: Skeleton()),
                    SizedBox(width: 200, child: Skeleton()),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _EmptyKind { followGraph, curated }

class _FeedPages extends ConsumerStatefulWidget {
  const _FeedPages({
    required this.posts,
    required this.onRefresh,
    required this.emptyKind,
    super.key,
  });

  final List<Post> posts;
  final Future<void> Function() onRefresh;
  final _EmptyKind emptyKind;

  @override
  ConsumerState<_FeedPages> createState() => _FeedPagesState();
}

class _FeedPagesState extends ConsumerState<_FeedPages> {
  /// MI-6 window: how many posts the "loaded pages" cover. The repository
  /// seam stays whole-list until the API wave lands cursor pagination —
  /// the window is the honest prefetch surface over it.
  int _visible = feedPageSize;
  bool _loadingMore = false;

  void _onPageChanged(int page, int visiblePosts, int total) {
    // MI-6: prefetch at 3 looks from the end.
    if (_loadingMore || visiblePosts >= total) return;
    if (page < visiblePosts - 3) return;
    unawaited(_loadMore());
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _visible >= widget.posts.length) return;
    setState(() => _loadingMore = true);
    // The pagination seam (stubbed until the API wave): one async
    // boundary, exactly where the cursor fetch will sit — the skeleton
    // plate renders across it.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    setState(() {
      _visible = min(_visible + feedPageSize, widget.posts.length);
      _loadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final posts = widget.posts;
    if (posts.isEmpty) {
      return EmptyStateBody(
        kind: switch (widget.emptyKind) {
          _EmptyKind.followGraph => EmptyStateKind.followingFeed,
          _EmptyKind.curated => EmptyStateKind.forYouFeed,
        },
        onCta: () => const ExploreRoute().go(context),
      );
    }

    final now = ref.watch(clockProvider)();
    final visiblePosts = min(_visible, posts.length);
    final caughtUp = visiblePosts >= posts.length;
    // MI-6: the divider sits after the <48h-fresh block (IG pattern) —
    // everything above it is new. An all-fresh feed earns it only at the
    // end once every page is in; an all-stale feed leads with content.
    final freshCount = posts
        .where((post) => now.difference(post.createdAt) < _freshWindow)
        .length;
    final int? dividerAfter;
    if (freshCount > 0 && freshCount < posts.length) {
      dividerAfter = freshCount <= visiblePosts ? freshCount : null;
    } else {
      dividerAfter = caughtUp ? visiblePosts : null;
    }

    final itemCount =
        visiblePosts + (dividerAfter != null ? 1 : 0) + (_loadingMore ? 1 : 0);

    return GradientRefreshSpinner(
      // MI-5 pull-to-refresh — failure keeps the rendered feed and
      // toasts (MI-18).
      onRefresh: () => runAction(context, widget.onRefresh),
      child: PageView.builder(
        scrollDirection: Axis.vertical,
        // Top-edge overscroll drives the MI-5 spinner on both platforms.
        physics: const PageScrollPhysics().applyTo(
          const EdgeResistPhysics(parent: AlwaysScrollableScrollPhysics()),
        ),
        itemCount: itemCount,
        onPageChanged: (page) =>
            _onPageChanged(page, visiblePosts, posts.length),
        itemBuilder: (context, index) {
          var postIndex = index;
          if (dividerAfter != null) {
            if (postIndex == dividerAfter) {
              // MI-6 — gated on the 48h freshness boundary.
              return const _CaughtUpPage();
            }
            if (postIndex > dividerAfter) postIndex -= 1;
          }
          if (postIndex < visiblePosts) {
            final post = posts[postIndex];
            return _FeedPlate(
              // Per-post widget state (open photo, heart burst) rides the
              // post identity, not the list position (D61).
              key: ValueKey<String>(post.id),
              post: post,
            );
          }
          // MI-6: the skeleton plate during the page fetch.
          return const _PlateSkeleton();
        },
      ),
    );
  }
}

class _CaughtUpPage extends StatelessWidget {
  const _CaughtUpPage();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return ColoredBox(
      color: colors.bgGround,
      child: const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: CaughtUpDivider(),
        ),
      ),
    );
  }
}

class _StoryRail extends ConsumerWidget {
  const _StoryRail({required this.stories});

  final List<StoryRailEntry> stories;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Semantics(
      container: true,
      label: l10n.feedStoriesLabel,
      child: SizedBox(
        height: 96,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s4,
          ),
          itemCount: stories.length,
          separatorBuilder: (context, index) =>
              const SizedBox(width: AppSpaceTokens.s16),
          itemBuilder: (context, index) {
            final story = stories[index];
            return StoryRailItem(
              username: story.username,
              image: seedMediaImageOrNull(story.avatarUrl),
              state: story.unseen
                  ? StoryRailItemState.unseen
                  : StoryRailItemState.seen,
              // Opens the designer's C9 profile (web FeedView parity:
              // the rail item links `/dashboard/{username}`), consuming
              // the ring on the way.
              onTap: () => unawaited(_openStory(context, ref, story)),
            );
          },
        ),
      ),
    );
  }

  Future<void> _openStory(
    BuildContext context,
    WidgetRef ref,
    StoryRailEntry story,
  ) async {
    await ref
        .read(homeFeedViewModelProvider.notifier)
        .markStorySeen(story.username);
    if (context.mounted) {
      await PublicProfileRoute(username: story.username).push<void>(context);
    }
  }
}

/// One look on the feed: the Figma `Art · Video Plate` over a still photo.
/// Double tap likes (MI-1), a long press opens the post options, a swipe
/// moves between a look's photos, the designer name opens the profile and
/// the caption opens the post.
class _FeedPlate extends ConsumerStatefulWidget {
  const _FeedPlate({required this.post, super.key});

  final Post post;

  @override
  ConsumerState<_FeedPlate> createState() => _FeedPlateState();
}

class _FeedPlateState extends ConsumerState<_FeedPlate> {
  // The caption panel's own padding and text rows (AppVideoPlate): the tap
  // targets sit exactly on the designer row and the two caption lines.
  static const double _designerRowHeight = 20;
  static const double _captionHeight = 42;
  static const double _railClearance = 76;
  static const double _badgeClearance = 60;

  int _photo = 0;

  Post get _post => widget.post;

  void _swipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 200) return;
    final last = _post.media.length - 1;
    setState(() {
      _photo = (velocity < 0 ? _photo + 1 : _photo - 1).clamp(0, last);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final post = _post;
    final photo = _photo.clamp(0, post.media.length - 1);
    final media = post.media[photo];
    final fitDetail = ref.watch(feedFitDetailProvider).value;
    final city =
        ref.watch(designerLocalityProvider(post.designer.username)).value ?? '';
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AppVideoPlate(
          designer: post.designer.displayName,
          city: city,
          caption: post.caption,
          price: postPriceLabel(l10n, post),
          madeLabel: l10n.feedMadeToMeasure,
          progress: (photo + 1) / post.media.length,
          image: seedMediaImage(media.url),
          semanticLabel: media.altText,
          fitReadout: fitDetail == null
              ? null
              : AppFitReadout(title: l10n.feedFitTitle, detail: fitDetail),
          // Engagement routes through the façade (CLASS 1) inside
          // runAction (CLASS 4) — a failed toggle toasts and every
          // surface stays at the old truth.
          actionRail: AppActionRail(
            likes: formatCount(post.likeCount),
            comments: formatCount(post.commentCount),
            saves: formatCount(post.saveCount),
            shares: formatCount(post.shareCount),
            likeLabel: post.liked ? l10n.feedUnlikeLabel : l10n.feedLikeLabel,
            commentLabel: l10n.feedCommentsLabel,
            saveLabel: post.saved ? l10n.feedUnsaveLabel : l10n.feedSaveLabel,
            shareLabel: l10n.feedShareLabel,
            liked: post.liked,
            saved: post.saved,
            onLike: () => unawaited(
              runAction(
                context,
                () => ref
                    .read(engagementActionsProvider.notifier)
                    .toggleLike(post.id),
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
            onComment: () => showPostComments(context, post.id),
            onShare: () => unawaited(
              sharePostLink(
                context,
                ref,
                post.id,
                authorUsername: post.designer.username,
                authorName: post.designer.displayName,
              ),
            ),
          ),
        ),
        // The media zone: the photo clear of the Fit Badge, the rail and the
        // caption panel, so a double tap never delays their taps.
        Positioned(
          left: 0,
          right: _railClearance,
          top: _badgeClearance,
          bottom: AppVideoPlate.panelHeight,
          child: DoubleTapLike(
            // MI-1: double-tap to like; the accessible like path stays
            // the Action Rail heart (the media zone is a gesture zone).
            liked: post.liked,
            onLike: () => unawaited(
              runAction(
                context,
                () => ref
                    .read(engagementActionsProvider.notifier)
                    .toggleLike(post.id),
              ),
            ),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: () => unawaited(
                showPostOptionsSheet(
                  context,
                  postId: post.id,
                  authorUsername: post.designer.username,
                  authorName: post.designer.displayName,
                ),
              ),
              onHorizontalDragEnd: post.media.length > 1 ? _swipe : null,
            ),
          ),
        ),
        Positioned(
          left: AppSpaceTokens.s16,
          bottom:
              AppVideoPlate.panelHeight -
              AppSpaceTokens.s16 -
              _designerRowHeight,
          width: 200,
          height: _designerRowHeight,
          child: Semantics(
            button: true,
            label: l10n.feedViewProfile(post.designer.username),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => PublicProfileRoute(
                username: post.designer.username,
              ).push<void>(context),
            ),
          ),
        ),
        Positioned(
          left: AppSpaceTokens.s16,
          bottom:
              AppVideoPlate.panelHeight -
              AppSpaceTokens.s16 -
              _designerRowHeight -
              AppSpaceTokens.s8 -
              _captionHeight,
          width: 276,
          height: _captionHeight,
          child: Semantics(
            button: true,
            label: l10n.feedOpenPost,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => PostDetailRoute(id: post.id).push<void>(context),
            ),
          ),
        ),
      ],
    );
  }
}

/// The MI-3 save path shared by C2 and C4: the toggle through the façade
/// inside `runAction`, then — on a SUCCESSFUL first-ever save — the
/// "Saved to your looks" toast (a failed save must never claim one).
Future<void> toggleSaveWithFirstSaveToast(
  BuildContext context,
  WidgetRef ref, {
  required String postId,
  required bool wasSaved,
}) async {
  final ok = await runAction(
    context,
    () => ref.read(engagementActionsProvider.notifier).toggleSave(postId),
  );
  if (ok && context.mounted) {
    await maybeShowFirstSaveToast(context, ref, wasSaved: wasSaved);
  }
}

/// MI-3: the first-ever save shows "Saved to your looks" with a View
/// action into the profile's saved looks (web `FeedView`/`first-save.ts`
/// parity — once per install, gated behind the persisted flag).
Future<void> maybeShowFirstSaveToast(
  BuildContext context,
  WidgetRef ref, {
  required bool wasSaved,
}) async {
  // Pre-toggle saved means this tap UN-saved — no toast (web parity).
  if (wasSaved) return;
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;
  final router = GoRouter.of(context);
  final claimed = await ref.read(firstSaveFlagProvider.notifier).claim();
  if (!claimed) return;
  showAppToastOn(
    messenger,
    l10n.feedFirstSaveToast,
    kind: ToastKind.success,
    actionLabel: l10n.feedFirstSaveView,
    onAction: () => router.go(const ProfileRoute().location),
  );
}

/// MI-9 share, A-11 shape: a two-option sheet — the public permalink
/// (web-implementation.md §4 `/p/{post_id}`) alone, or with the latest
/// measurements as text for make-me-this-style requests (body data
/// never rides a share by default). Each option goes through the
/// platform share sheet; environments without one (widget tests,
/// desktop hosts) degrade to the clipboard-copy idiom with its
/// confirmation snack. True when the viewer blocked the author from the
/// card's Report, so the caller ends it the way a direct Block ends.
Future<bool> sharePostLink(
  BuildContext context,
  WidgetRef ref,
  String postId, {
  String? authorUsername,
  String? authorName,
}) async {
  if (!context.windowClass.isCompact) {
    return _shareCard(
      context,
      ref,
      postId,
      authorUsername: authorUsername,
      authorName: authorName,
    );
  }
  final l10n = context.l10n;
  final theme = Theme.of(context);
  final colors = theme.extension<AppColors>()!;
  final radii = theme.extension<AppRadii>()!;
  final typography = theme.extension<AppTypography>()!;
  final ios = AppPlatform.resolve(context).isIos;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    barrierColor: kModalDim,
    backgroundColor: colors.bgSurface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(radii.xl)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          0,
          AppSpaceTokens.s16,
          AppSpaceTokens.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Figma Sheet handle row: iOS 28 high with a 36 x 5 grabber,
            // Android 48 high with a 32 x 4 drag handle.
            SizedBox(
              height: ios ? 28 : 48,
              child: Center(
                child: Container(
                  width: ios ? 36 : 32,
                  height: ios ? 5 : 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(radii.full),
                  ),
                ),
              ),
            ),
            Button(
              label: l10n.shareLinkOnly,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                unawaited(
                  ref
                      .read(engagementActionsProvider.notifier)
                      .countShare(postId),
                );
                unawaited(
                  _share(context, postPermalink(postId), l10n.feedShareCopied),
                );
              },
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Button(
              label: l10n.shareLinkWithMeasurements,
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {
                Navigator.of(sheetContext).pop();
                unawaited(
                  ref
                      .read(engagementActionsProvider.notifier)
                      .countShare(postId),
                );
                unawaited(_shareWithMeasurements(context, ref, postId));
              },
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            Text(
              l10n.shareWithMeasurementsHint,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    ),
  );
  return false;
}

enum _ShareChoice { message, copyLink, measurements, report }

/// The iPad Share Sheet Card (Figma "Share Look"): Send in Message, Copy
/// Link and Report as 48 high rows on a frosted card; Share Link + My
/// Measurements keeps the capability the phone sheet has. Send in Message
/// goes through the platform share sheet, whose Messages target sends the
/// link.
Future<bool> _shareCard(
  BuildContext context,
  WidgetRef ref,
  String postId, {
  String? authorUsername,
  String? authorName,
}) async {
  final l10n = context.l10n;
  final own = await isSignedInAccount(
    ProviderScope.containerOf(context),
    authorUsername,
  );
  if (!context.mounted) return false;
  final choice = await Sheet.show<_ShareChoice>(
    context,
    title: l10n.shareLookTitle,
    glass: true,
    bodyPadding: EdgeInsets.zero,
    child: Builder(
      builder: (context) {
        void pick(_ShareChoice choice) => Navigator.of(context).pop(choice);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MenuItem(
              dense: true,
              icon: LucideIcons.send,
              label: l10n.shareSendInMessage,
              onPressed: () => pick(_ShareChoice.message),
            ),
            MenuItem(
              dense: true,
              icon: LucideIcons.link,
              label: l10n.postOptionsCopyLink,
              onPressed: () => pick(_ShareChoice.copyLink),
            ),
            MenuItem(
              dense: true,
              icon: LucideIcons.ruler,
              label: l10n.shareLinkWithMeasurements,
              onPressed: () => pick(_ShareChoice.measurements),
            ),
            if (!own)
              MenuItem(
                dense: true,
                icon: LucideIcons.flag,
                label: l10n.shareReport,
                kind: MenuItemKind.destructive,
                onPressed: () => pick(_ShareChoice.report),
              ),
          ],
        );
      },
    ),
  );
  if (choice == null || !context.mounted) return false;
  switch (choice) {
    case _ShareChoice.message:
      unawaited(
        ref.read(engagementActionsProvider.notifier).countShare(postId),
      );
      await _share(context, postPermalink(postId), l10n.feedShareCopied);
    case _ShareChoice.copyLink:
      await copyPostPermalink(context, postId);
    case _ShareChoice.measurements:
      unawaited(
        ref.read(engagementActionsProvider.notifier).countShare(postId),
      );
      await _shareWithMeasurements(context, ref, postId);
    case _ShareChoice.report:
      return showReportSheet(
        context,
        ReportSubject(ReportSubjectKind.post, postId),
        blockUsername: authorUsername,
        blockName: authorName,
      );
  }
  return false;
}

Future<void> _share(
  BuildContext context,
  String text,
  String copiedSnack,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await SharePlus.instance.share(ShareParams(text: text));
  } on Object {
    await Clipboard.setData(ClipboardData(text: text));
    showAppToastOn(messenger, copiedSnack, kind: ToastKind.success);
  }
}

Future<void> _shareWithMeasurements(
  BuildContext context,
  WidgetRef ref,
  String postId,
) async {
  final copied = context.l10n.feedShareCopiedWithMeasurements;
  var text = postPermalink(postId);
  try {
    final sessions = await ref
        .read(measurementRepositoryProvider)
        .vaultSessions();
    final latest = latestMeasurements(sessions);
    if (latest.isNotEmpty) {
      text = '$text\n\n${measurementsShareText(latest)}';
    }
  } on Object {
    // vault unavailable — share the link alone
  }
  if (!context.mounted) return;
  await _share(context, text, copied);
}
