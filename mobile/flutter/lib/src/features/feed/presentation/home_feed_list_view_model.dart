import 'package:apparule/src/core/paging/paged_state.dart';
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
/// page may exist (the cursor is the next page's number).
typedef HomeFeedPages = PagedState<FeedItem>;

/// [feed] without the cards of the accounts this phone blocked (their posts,
/// Reels and what they reposted), at once, whatever the re-read has reached.
AsyncValue<HomeFeedPages> homeFeedWithoutBlocked(
  AsyncValue<HomeFeedPages> feed,
  Set<String> hidden, {
  Set<String> deleted = const <String>{},
}) => withoutBlocked<HomeFeedPages>(
  feed,
  hidden,
  (pages, blocked) => pages.copyWith(
    items: <FeedItem>[
      for (final item in pages.items)
        if (!switch (item) {
          FeedPostItem(:final post) =>
            blocked(post.designer.username) || deleted.contains(post.id),
          FeedReelItem(:final reel) => blocked(reel.designer),
          _ => false,
        })
          item,
    ],
  ),
);

/// What makes two cards the same one when a page repeats a card (sponsored
/// cards have none: each serve is its own).
String? _key(FeedItem item) => switch (item) {
  FeedPostItem(:final post) => 'post:${post.id}',
  FeedReelItem(:final reel) => 'reel:${reel.id}',
  FeedSponsoredItem() => null,
};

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
    return PagedState<FeedItem>(
      items: items,
      nextCursor: hasMore ? '$_loadedPages' : null,
    );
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

  /// Appends the next page; a no-op while one loads, after the last, and
  /// while a failed one waits for [retry].
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        !current.hasMore ||
        current.loadingMore ||
        current.loadMoreError != null) {
      return;
    }
    state = AsyncData(current.copyWith(loadingMore: true));
    final List<FeedItem> chunk;
    try {
      chunk = await _fetch(_loadedPages);
    } on Object catch (error) {
      state = AsyncData(
        (state.value ?? current).copyWith(
          loadingMore: false,
          loadMoreError: error,
        ),
      );
      return;
    }
    _loadedPages += 1;
    final latest = state.value ?? current;
    final seen = <String>{for (final item in latest.items) ?_key(item)};
    state = AsyncData(
      latest.copyWith(
        items: <FeedItem>[
          ...latest.items,
          for (final item in _shown(chunk))
            if (_key(item) == null || seen.add(_key(item)!)) item,
        ],
        nextCursor: chunk.isNotEmpty ? '$_loadedPages' : null,
        loadingMore: false,
      ),
    );
  }

  /// Tries the page that failed again.
  Future<void> retry() async {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(loadMoreError: null));
    await loadMore();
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
  final all =
      (await ref.watch(notificationRepositoryProvider).notificationsPage())
          .items;
  return all.any((n) => n.unread && notificationShown(n.kind, live: live));
}
