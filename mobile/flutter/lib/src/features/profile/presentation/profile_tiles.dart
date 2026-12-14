import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart' show PagedFooter;
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/deleted_posts.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show reelLocation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// One tile of a profile grid: a look, a Reel, or a repost.
@immutable
class ProfileTileData {
  const ProfileTileData({
    required this.id,
    required this.image,
    required this.label,
    this.reel = false,
    this.views,
    this.reposted = false,
    this.turnaroundDays = 0,
  });

  final String id;
  final ImageProvider<Object>? image;
  final String label;
  final bool reel;

  /// A Reel's view count, formatted.
  final String? views;
  final bool reposted;

  /// A look's turnaround in days; 0 where it states none.
  final int turnaroundDays;
}

ProfileTileData _postTile(Post post, {bool reposted = false}) =>
    ProfileTileData(
      id: post.id,
      image: post.media.isEmpty
          ? null
          : seedMediaImage(
              post.media.first.url,
              width: ImageWidth.tile,
              rungs: post.media.first.rungs,
            ),
      label: post.media.isEmpty ? post.caption : post.media.first.altText,
      reel: post.reel,
      reposted: reposted,
      turnaroundDays: post.turnaroundDays,
    );

/// Which list a tab loads: the account and the tab.
typedef ProfileTilesKey = ({String username, ProfileTab tab});

/// The shortest turnaround across the [looks] loaded, for "Ready in N days";
/// null when no look states one.
int? shortestTurnaround(List<ProfileTileData> looks) {
  final days = <int>[
    for (final look in looks)
      if (look.turnaroundDays > 0) look.turnaroundDays,
  ];
  return days.isEmpty ? null : days.reduce((a, b) => a < b ? a : b);
}

/// The tabs' grids, each loaded on its own a page at a time so a failed tab
/// shows its own error under a header that already drew.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final profileTilesProvider = AsyncNotifierProvider.autoDispose
    .family<ProfileTilesNotifier, PagedState<ProfileTileData>, ProfileTilesKey>(
      ProfileTilesNotifier.new,
    );

class ProfileTilesNotifier extends PagedNotifier<ProfileTileData> {
  ProfileTilesNotifier(this.key);

  final ProfileTilesKey key;

  @override
  Future<PagedState<ProfileTileData>> build() async {
    // The own header's re-read (a post, a save, a follow) re-reads the looks
    // and the saved looks.
    if (key.tab == ProfileTab.saved) {
      await ref.watch(profileViewModelProvider.future);
    } else if (key.tab == ProfileTab.looks) {
      SignedInViewer? viewer;
      try {
        viewer = await ref.watch(signedInViewerProvider.future);
      } on Object {
        viewer = null;
      }
      if (viewer != null && viewer.owns(key.username)) {
        await ref.watch(profileViewModelProvider.future);
      }
    }
    return super.build();
  }

  @override
  Future<PagedPage<ProfileTileData>> fetchPage(String? cursor) async {
    final posts = ref.read(postRepositoryProvider);
    switch (key.tab) {
      case ProfileTab.reels:
        final page = await ref
            .read(reelRepositoryProvider)
            .viewsPage(key.username, cursor: cursor);
        return PagedPage<ProfileTileData>(<ProfileTileData>[
          for (final reel in page.items)
            ProfileTileData(
              id: reel.id,
              image: seedMediaImageOrNull(
                reel.posterAsset,
                width: ImageWidth.tile,
              ),
              label: reel.caption,
              reel: true,
              views: formatCount(reel.views),
            ),
        ], page.nextCursor);
      case ProfileTab.reposts:
        return _tiles(
          await posts.repostsPage(key.username, cursor: cursor),
          reposted: true,
        );
      case ProfileTab.tagged:
        return _tiles(await posts.taggedPage(key.username, cursor: cursor));
      case ProfileTab.looks:
        return _tiles(await posts.postsPage(key.username, cursor: cursor));
      case ProfileTab.saved:
        return _tiles(await posts.savedPostsPage(cursor: cursor));
      case ProfileTab.shop:
        return const PagedPage<ProfileTileData>(<ProfileTileData>[]);
    }
  }

  PagedPage<ProfileTileData> _tiles(
    PagedPage<Post> page, {
    bool reposted = false,
  }) => PagedPage<ProfileTileData>(<ProfileTileData>[
    for (final post in page.items) _postTile(post, reposted: reposted),
  ], page.nextCursor);

  @override
  Object keyOf(ProfileTileData item) => item.id;
}

/// The next-page call of the tab's grid for the page's scroller; null while
/// nothing more is asked (loading, failed, at the end, or a tab with no
/// grid).
VoidCallback? profileTabNearEnd(
  WidgetRef ref,
  String username,
  ProfileTab tab,
) {
  if (tab == ProfileTab.shop) return null;
  final key = (username: username, tab: tab);
  final state = ref.watch(profileTilesProvider(key)).value;
  if (state == null ||
      !state.hasMore ||
      state.loadingMore ||
      state.loadMoreError != null) {
    return null;
  }
  return () =>
      unawaited(ref.read(profileTilesProvider(key).notifier).loadMore());
}

/// Pull to refresh of a profile page: [header] re-reads the header, and the
/// tab's grid reads its first page again beside it. A grid that follows the
/// header's re-read ([headerRereadsLooks]: the own Looks tab) is only awaited.
Future<void> refreshProfileTab(
  WidgetRef ref,
  String username,
  ProfileTab tab, {
  required Future<void> Function() header,
  required bool headerRereadsLooks,
}) async {
  final key = (username: username, tab: tab);
  final follows = tab == ProfileTab.looks && headerRereadsLooks;
  await Future.wait<void>(<Future<void>>[
    header(),
    if (tab == ProfileTab.shop)
      ref.refresh(shopProvider(username).future)
    else if (!follows)
      ref.read(profileTilesProvider(key).notifier).refresh(),
  ]);
  if (follows) await ref.read(profileTilesProvider(key).future);
}

/// The profile grids' columns on every window size (Figma `Profile ·
/// Designer Looks`): the tile and gap are the picture grid standard.
const int _columns = 3;

/// The content sliver of the selected tab: the grid with its paging foot, six
/// skeleton tiles while the first page loads, the tab's empty state, its
/// error with Try Again, or the private-account message.
class ProfileTabSliver extends ConsumerWidget {
  const ProfileTabSliver({
    required this.username,
    required this.tab,
    required this.own,
    this.isPrivate = false,
    this.aboveTabBar = false,
    super.key,
  });

  final String username;
  final ProfileTab tab;

  /// The viewer's own profile: copy speaks to "you".
  final bool own;

  /// A private account the viewer does not follow: nothing is listed.
  final bool isPrivate;

  /// The profile is the You tab: a centred state sits in the gap above the
  /// floating tab bar.
  final bool aboveTabBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isPrivate) {
      return _Centered(
        const EmptyState(kind: EmptyStateKind.privateAccount),
        aboveTabBar: aboveTabBar,
      );
    }
    if (tab == ProfileTab.shop) return _shop(context, ref);
    final key = (username: username, tab: tab);
    return switch (ref.watch(profileTilesProvider(key))) {
      AsyncValue(:final value?) => _loaded(context, ref, key, value),
      AsyncError() => _Centered(
        aboveTabBar: aboveTabBar,
        StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: context.l10n.profileTilesErrorTitle(_errorName(context, tab)),
          body: context.l10n.discoverErrorBody,
          actionLabel: context.l10n.discoverErrorAction,
          onAction: () => ref.invalidate(profileTilesProvider(key)),
        ),
      ),
      _ => const ProfileTilesSkeleton(),
    };
  }

  Widget _shop(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(shopProvider(username))) {
      AsyncData(:final value) when value.items.isEmpty => _Centered(
        aboveTabBar: aboveTabBar,
        const EmptyState(kind: EmptyStateKind.looks),
      ),
      AsyncData(:final value) => SliverPadding(
        padding: appScrollPadding(context, EdgeInsets.zero),
        sliver: SliverGrid(
          gridDelegate: photoGridDelegate(columns: _columns),
          delegate: SliverChildBuilderDelegate(childCount: value.items.length, (
            context,
            index,
          ) {
            final item = value.items[index];
            return ReelGridTile(
              image: item.imageUrl.isEmpty
                  ? null
                  : seedMediaImage(item.imageUrl, width: ImageWidth.tile),
              semanticLabel: item.name,
              kind: ReelGridKind.post,
              onPressed: () => unawaited(
                launchUrl(
                  Uri.parse(item.url),
                  mode: LaunchMode.externalApplication,
                ),
              ),
            );
          }),
        ),
      ),
      AsyncError() => _Centered(
        aboveTabBar: aboveTabBar,
        StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: context.l10n.copy071,
          body: context.l10n.discoverErrorBody,
          actionLabel: context.l10n.discoverErrorAction,
          onAction: () => ref.invalidate(shopProvider(username)),
        ),
      ),
      _ => const ProfileTilesSkeleton(),
    };
  }

  static String _errorName(BuildContext context, ProfileTab tab) {
    final l10n = context.l10n;
    return switch (tab) {
      ProfileTab.looks => l10n.profileTilesNameLooks,
      ProfileTab.reels => l10n.profileTilesNameReels,
      ProfileTab.reposts => l10n.profileTilesNameReposts,
      ProfileTab.tagged => l10n.profileTilesNameTagged,
      ProfileTab.shop => l10n.profileTilesNameShop,
      ProfileTab.saved => l10n.youShortcutSaved,
    };
  }

  Widget _loaded(
    BuildContext context,
    WidgetRef ref,
    ProfileTilesKey key,
    PagedState<ProfileTileData> state,
  ) {
    final deleted = ref.watch(deletedPostsProvider);
    final tiles = <ProfileTileData>[
      for (final t in state.items)
        if (t.reel || !deleted.contains(t.id)) t,
    ];
    if (tiles.isEmpty && !state.hasMore) {
      return _Centered(_empty(context), aboveTabBar: aboveTabBar);
    }
    return SliverPadding(
      padding: appScrollPadding(context, EdgeInsets.zero),
      sliver: SliverMainAxisGroup(
        slivers: <Widget>[
          SliverGrid(
            gridDelegate: photoGridDelegate(columns: _columns),
            delegate: SliverChildBuilderDelegate(childCount: tiles.length, (
              context,
              index,
            ) {
              final tile = tiles[index];
              return ReelGridTile(
                image: tile.image,
                semanticLabel: tile.label,
                kind: tile.reel ? ReelGridKind.reel : ReelGridKind.post,
                views: tile.views,
                reposted: tile.reposted,
                onPressed: () => tile.reel
                    ? context.push<void>(reelLocation(tile.id))
                    : PostDetailRoute(id: tile.id).push<void>(context),
              );
            }),
          ),
          PagedFooter<ProfileTileData>(
            state: state,
            gridDelegate: photoGridDelegate(columns: _columns),
            skeleton: const Skeleton(kind: SkeletonKind.tile),
            onRetry: () =>
                unawaited(ref.read(profileTilesProvider(key).notifier).retry()),
          ),
        ],
      ),
    );
  }

  EmptyState _empty(BuildContext context) {
    final owner = own ? EmptyStateOwner.self : EmptyStateOwner.other;
    return switch (tab) {
      ProfileTab.saved => const EmptyState(kind: EmptyStateKind.saved),
      ProfileTab.looks => const EmptyState(kind: EmptyStateKind.looks),
      ProfileTab.reels => EmptyState(
        kind: EmptyStateKind.profileReels,
        owner: owner,
      ),
      ProfileTab.reposts => EmptyState(
        kind: EmptyStateKind.reposts,
        owner: owner,
      ),
      ProfileTab.shop => const EmptyState(kind: EmptyStateKind.looks),
      ProfileTab.tagged => EmptyState(
        kind: EmptyStateKind.tagged,
        owner: owner,
      ),
    };
  }
}

class _Centered extends StatelessWidget {
  const _Centered(this.child, {required this.aboveTabBar});

  final Widget child;
  final bool aboveTabBar;

  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    // On the You tab the state centres between the tabs and the top of the
    // tab bar; elsewhere the inset sits above and below alike, so the state
    // stays centred while its last line still clears the home indicator.
    child: Padding(
      padding: aboveTabBar
          ? EdgeInsets.only(bottom: tabBarClearance(context))
          : EdgeInsets.symmetric(
              vertical: MediaQuery.paddingOf(context).bottom,
            ),
      child: Center(child: child),
    ),
  );
}

/// The grid's loading drawing: six tiles in the loaded grid's geometry.
class ProfileTilesSkeleton extends StatelessWidget {
  const ProfileTilesSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SliverGrid(
    gridDelegate: photoGridDelegate(columns: _columns),
    delegate: SliverChildBuilderDelegate(
      childCount: 6,
      (context, index) => const Skeleton(kind: SkeletonKind.tile),
    ),
  );
}
