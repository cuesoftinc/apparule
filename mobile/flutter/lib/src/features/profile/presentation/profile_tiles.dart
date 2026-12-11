import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show reelLocation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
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
  });

  final String id;
  final ImageProvider<Object>? image;
  final String label;
  final bool reel;

  /// A Reel's view count, formatted.
  final String? views;
  final bool reposted;
}

ProfileTileData _postTile(Post post, {bool reposted = false}) =>
    ProfileTileData(
      id: post.id,
      image: post.media.isEmpty ? null : seedMediaImage(post.media.first.url),
      label: post.media.isEmpty ? post.caption : post.media.first.altText,
      reposted: reposted,
    );

/// The tiles of a posts list (the Looks tab).
List<ProfileTileData> profileLookTiles(List<Post> posts) => <ProfileTileData>[
  for (final post in posts) _postTile(post),
];

/// Which list a tab loads: the account and the tab.
typedef ProfileTilesKey = ({String username, ProfileTab tab});

/// The Reels, Reposts and Tagged tabs, each loaded on its own so a failed
/// tab shows its own error under a header that already drew.
final FutureProviderFamily<List<ProfileTileData>, ProfileTilesKey>
profileTilesProvider = FutureProvider.autoDispose
    .family<List<ProfileTileData>, ProfileTilesKey>((ref, key) async {
      final posts = ref.watch(postRepositoryProvider);
      switch (key.tab) {
        case ProfileTab.reels:
          final reels = await ref
              .watch(reelRepositoryProvider)
              .viewsFor(key.username);
          return <ProfileTileData>[
            for (final reel in reels)
              ProfileTileData(
                id: reel.id,
                image: seedMediaImageOrNull(reel.posterAsset),
                label: reel.caption,
                reel: true,
                views: formatCount(reel.views),
              ),
          ];
        case ProfileTab.reposts:
          return <ProfileTileData>[
            for (final post in await posts.repostsOf(key.username))
              _postTile(post, reposted: true),
          ];
        case ProfileTab.tagged:
          return profileLookTiles(await posts.taggedIn(key.username));
        case ProfileTab.looks:
        case ProfileTab.shop:
          return const <ProfileTileData>[];
      }
    });

/// The profile grids' columns on every window size (Figma `Profile ·
/// Designer Looks`): the tile and gap are the picture grid standard.
const int _columns = 3;

/// The content sliver of the selected tab: the grid, six skeleton tiles
/// while the list loads, the tab's empty state, its error with Try Again, or
/// the private-account message. [looks] feeds the Looks tab.
class ProfileTabSliver extends ConsumerWidget {
  const ProfileTabSliver({
    required this.username,
    required this.tab,
    required this.looks,
    required this.own,
    required this.shopperLooksAreSaved,
    this.isPrivate = false,
    this.aboveTabBar = false,
    super.key,
  });

  final String username;
  final ProfileTab tab;
  final List<Post> looks;

  /// The viewer's own profile: copy speaks to "you".
  final bool own;

  /// The Looks tab lists saved looks (a shopper's own profile).
  final bool shopperLooksAreSaved;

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
    if (tab == ProfileTab.looks) {
      return _loaded(context, profileLookTiles(looks));
    }
    if (tab == ProfileTab.shop) return _shop(context, ref);
    final key = (username: username, tab: tab);
    return switch (ref.watch(profileTilesProvider(key))) {
      AsyncData(:final value) => _loaded(context, value),
      AsyncError() => _Centered(
        aboveTabBar: aboveTabBar,
        StateMessage(
          kind: StateMessageKind.error,
          icon: AppIcons.alertCircle,
          title: context.l10n.profileTilesErrorTitle(
            _errorName(context, tab),
          ),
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
              image: item.imageUrl.isEmpty ? null : NetworkImage(item.imageUrl),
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
    };
  }

  Widget _loaded(BuildContext context, List<ProfileTileData> tiles) {
    if (tiles.isEmpty) {
      return _Centered(_empty(context), aboveTabBar: aboveTabBar);
    }
    return SliverPadding(
      padding: appScrollPadding(context, EdgeInsets.zero),
      sliver: SliverGrid(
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
    );
  }

  EmptyState _empty(BuildContext context) => switch (tab) {
    ProfileTab.looks when shopperLooksAreSaved => const EmptyState(
      kind: EmptyStateKind.saved,
    ),
    ProfileTab.looks => const EmptyState(kind: EmptyStateKind.looks),
    ProfileTab.reels => const EmptyState(kind: EmptyStateKind.profileReels),
    ProfileTab.reposts => EmptyState(
      kind: EmptyStateKind.reposts,
      body: own ? null : context.l10n.profileRepostsEmptyOther,
    ),
    ProfileTab.shop => const EmptyState(kind: EmptyStateKind.looks),
    ProfileTab.tagged => EmptyState(
      kind: EmptyStateKind.tagged,
      body: own ? null : context.l10n.profileTaggedEmptyOther,
    ),
  };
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
