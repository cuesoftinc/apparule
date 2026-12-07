import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/story_rail_entry.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_view_model.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/block_actions.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';

/// The accounts the server hides from this viewer: what the API does once a
/// block lands (flows/trust-safety.md §3). The fakes below read it the way
/// the API's lists do, so a surface that is not re-read keeps the stale row.
class _Server {
  final Set<String> blocked = <String>{};
}

class _Safety extends SafetyRepositoryFake {
  _Safety(this.server);

  final _Server server;

  @override
  Future<void> block(String username, {ReportSubject? from}) async {
    await super.block(username, from: from);
    server.blocked.add(username);
  }

  @override
  Future<void> unblock(String username) async {
    await super.unblock(username);
    server.blocked.remove(username);
  }
}

class _Posts extends PostRepositoryFake {
  _Posts(this.server) : super(now: () => DateTime.utc(2026, 7, 22, 12));

  final _Server server;

  bool _shown(Post p) => !server.blocked.contains(p.designer.username);

  @override
  Future<List<Post>> homeFeed() async =>
      (await super.homeFeed()).where(_shown).toList();

  @override
  Future<List<StoryRailEntry>> storyRail() async => (await super.storyRail())
      .where((e) => !server.blocked.contains(e.username))
      .toList();

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    bool nearMe = false,
  }) async {
    final all = await super.explore(query: query, tag: tag, nearMe: nearMe);
    return all.copyWith(posts: all.posts.where(_shown).toList());
  }
}

class _Reels extends ReelRepositoryFake {
  _Reels(this.server);

  final _Server server;

  @override
  Future<List<Reel>> reels({bool following = false}) async =>
      (await super.reels(
        following: following,
      )).where((r) => !server.blocked.contains(r.designer)).toList();
}

class _Stories extends StoryRepositoryFake {
  _Stories(this.server);

  final _Server server;

  @override
  Future<List<StoryTrayEntry>> tray() async => (await super.tray())
      .where((e) => !server.blocked.contains(e.username))
      .toList();
}

Iterable<String> _feedAuthors(HomeFeedPages pages) => <String>[
  for (final item in pages.items)
    if (item is FeedPostItem) item.post.designer.username,
];

/// The one post-block step (Apple guideline 1.2): the moment a block lands
/// every mounted surface re-derives, so the blocked person's looks, stories
/// and Reels leave Home, For You, the tray and Reels without a pull to
/// refresh, and come back after Unblock.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Server server;
  late _Safety safety;
  late ProviderContainer container;

  setUp(() {
    server = _Server();
    safety = _Safety(server);
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: _Posts(server),
        reelRepository: _Reels(server),
        storyRepository: _Stories(server),
        safetyRepository: safety,
      ),
    );
    addTearDown(container.dispose);
    // Mounted surfaces, as the shell keeps every branch mounted.
    container
      ..listen(homeFeedViewModelProvider, (_, _) {})
      ..listen(homeFeedListProvider(FeedTab.following), (_, _) {})
      ..listen(homeFeedListProvider(FeedTab.forYou), (_, _) {})
      ..listen(homeStoryTrayProvider, (_, _) {})
      ..listen(reelsListProvider(ReelsTab.reels), (_, _) {})
      ..listen(blockedAccountsProvider, (_, _) {});
  });

  test('a block takes the person off every mounted list at once, and an '
      'unblock brings them back', () async {
    final home = await container.read(homeFeedViewModelProvider.future);
    final target = home.posts.first.designer.username;
    final reels = await container.read(
      reelsListProvider(ReelsTab.reels).future,
    );
    final reelAuthor = reels.first.designer;
    final tray = await container.read(homeStoryTrayProvider.future);
    final storyAuthor = tray
        .firstWhere((e) => e.ad == null && e.liveStreamId == null)
        .username;

    // Read before the block: each list shows the person, so their absence
    // later is the block and not a list that never had them.
    expect(home.posts.map((p) => p.designer.username), contains(target));
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.following).future),
      ),
      contains(target),
    );
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.forYou).future),
      ),
      contains(target),
    );
    expect(await container.read(blockedAccountsProvider.future), isEmpty);

    final actions = container.read(blockActionsProvider.notifier);
    await actions.block(
      target,
      from: ReportSubject(ReportSubjectKind.post, home.posts.first.id),
    );
    await actions.block(reelAuthor);
    await actions.block(storyAuthor);

    final after = await container.read(homeFeedViewModelProvider.future);
    expect(
      after.posts.map((p) => p.designer.username),
      isNot(contains(target)),
    );
    expect(after.stories.map((s) => s.username), isNot(contains(target)));
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.following).future),
      ),
      isNot(contains(target)),
    );
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.forYou).future),
      ),
      isNot(contains(target)),
    );
    expect(
      (await container.read(
        reelsListProvider(ReelsTab.reels).future,
      )).map((r) => r.designer),
      isNot(contains(reelAuthor)),
    );
    expect(
      (await container.read(
        homeStoryTrayProvider.future,
      )).map((e) => e.username),
      isNot(contains(storyAuthor)),
    );
    expect(
      (await container.read(
        blockedAccountsProvider.future,
      )).map((a) => a.username),
      containsAll(<String>[target, reelAuthor, storyAuthor]),
    );
    // The block carries where it was made, for the staff signal.
    expect(safety.blockSources.first.from?.kind, ReportSubjectKind.post);

    await actions.unblock(target);
    final back = await container.read(homeFeedViewModelProvider.future);
    expect(back.posts.map((p) => p.designer.username), contains(target));
    expect(
      (await container.read(
        blockedAccountsProvider.future,
      )).map((a) => a.username),
      isNot(contains(target)),
    );
  });
}
