import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'home_feed_list_view_model.g.dart';

/// What the Home list renders: the cards loaded so far and whether another
/// page may exist.
typedef HomeFeedPages = ({List<FeedItem> items, bool hasMore});

/// [feed] without the cards of the accounts this phone blocked (their posts,
/// Reels and what they reposted), at once, whatever the re-read has reached.
AsyncValue<HomeFeedPages> homeFeedWithoutBlocked(
  AsyncValue<HomeFeedPages> feed,
  Set<String> hidden,
) => withoutBlocked<HomeFeedPages>(
  feed,
  hidden,
  (pages, blocked) => (
    items: <FeedItem>[
      for (final item in pages.items)
        if (!switch (item) {
          FeedPostItem(:final post) => blocked(post.designer.username),
          FeedReelItem(:final reel) => blocked(reel.designer),
          _ => false,
        })
          item,
    ],
    hasMore: pages.hasMore,
  ),
);

/// The Home list of one tab (Following or For You): pages of cards from the
/// [FeedRepository], each page appended as the list nears its end. Engagement
/// mutations invalidate it through `EngagementActions`; it then reloads every
/// page already shown, so the list keeps its length.
@riverpod
class HomeFeedList extends _$HomeFeedList {
  int _loadedPages = 1;

  @override
  Future<HomeFeedPages> build(FeedTab tab) async {
    // Reel cards only where the deployment runs Reels.
    ref.watch(capabilityShownProvider(Capability.reels));
    final items = <FeedItem>[];
    var hasMore = true;
    for (var page = 0; page < _loadedPages && hasMore; page++) {
      final chunk = await _fetch(page);
      items.addAll(_shown(chunk));
      hasMore = chunk.isNotEmpty;
    }
    return (items: items, hasMore: hasMore);
  }

  List<FeedItem> _shown(List<FeedItem> chunk) {
    if (ref.read(capabilityShownProvider(Capability.reels))) return chunk;
    return <FeedItem>[
      for (final item in chunk)
        if (item is! FeedReelItem &&
            !(item is FeedSponsoredItem && item.reel != null))
          item,
    ];
  }

  Future<List<FeedItem>> _fetch(int page) {
    final repository = ref.read(feedRepositoryProvider);
    return tab == FeedTab.following
        ? repository.following(page: page)
        : repository.forYou(page: page);
  }

  /// Appends the next page; a no-op while one loads or when none is left.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || state.isLoading) return;
    final chunk = await _fetch(_loadedPages);
    _loadedPages += 1;
    state = AsyncData((
      items: <FeedItem>[...current.items, ..._shown(chunk)],
      hasMore: chunk.isNotEmpty,
    ));
  }

  /// Pull to refresh: back to the first page.
  Future<void> refresh() {
    _loadedPages = 1;
    ref.invalidateSelf();
    return future;
  }
}

/// The story tray above the Home list: Live first, then Your Story, then the
/// designers the viewer follows. No LIVE ring where the deployment runs no
/// live, and no Your Story where no story can be made and none is up.
@riverpod
Future<List<StoryTrayEntry>> homeStoryTray(Ref ref) async {
  final live = ref.watch(capabilityShownProvider(Capability.live));
  final add = ref.watch(capabilityAllowedProvider(Capability.uploadsImages));
  final tray = await ref.watch(storyTrayProvider.future);
  return <StoryTrayEntry>[
    for (final entry in tray)
      if ((live || entry.kind != StoryTrayKind.live) &&
          (add || entry.kind != StoryTrayKind.own || entry.hasStory))
        entry,
  ];
}

/// The campaign behind a sponsored card.
@riverpod
Future<Campaign> feedAdCampaign(Ref ref, String id) =>
    ref.watch(adsRepositoryProvider).campaign(id);

/// Whether any notification is unread: the bell's dot. A kind the
/// deployment does not run never dots it.
@riverpod
Future<bool> homeUnreadNotifications(Ref ref) async {
  final live = ref.watch(capabilityShownProvider(Capability.live));
  final all = await ref.watch(notificationRepositoryProvider).notifications();
  return all.any((n) => n.unread && notificationShown(n.kind, live: live));
}
