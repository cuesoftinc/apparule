import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/sample/sample_conversations.dart';
import 'package:apparule/src/core/sample/sample_events.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/feed/data/feed_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_sheet.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/messaging/presentation/message_cards.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/block_actions.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/blocking_server.dart';
import '../../../../helpers/in_memory_persistence.dart';

Iterable<String> _feedAuthors(HomeFeedPages pages) => <String>[
  for (final item in pages.items)
    if (item is FeedPostItem) item.post.designer.username,
];

List<Post> _feedPosts(HomeFeedPages pages) => <Post>[
  for (final item in pages.items)
    if (item is FeedPostItem) item.post,
];

Iterable<String?> _reposters(HomeFeedPages pages) => <String?>[
  for (final item in pages.items)
    if (item is FeedPostItem) item.repostedBy,
];

/// Lets every listened surface finish the read a block or unblock started.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 60));

/// The one post-block step (Apple guideline 1.2): the moment a block lands
/// every mounted surface re-derives, so the blocked person's looks, reposts,
/// stories, Reels, comments, profile, follow edge and chat leave without a
/// pull to refresh, and come back after Unblock.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BlockingSafety safety;
  late ProviderContainer container;

  setUp(() {
    final world = BlockingWorld();
    safety = world.safety;
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: world.posts,
        reelRepository: world.reels,
        storyRepository: world.stories,
        conversationRepository: world.conversations,
        feedRepository: world.feed,
        safetyRepository: safety,
        liveRepository: world.live,
        eventRepository: world.events,
      ),
    );
    addTearDown(container.dispose);
  });

  test("a blocked host's events and live streams leave Events, Runways and "
      'the rail, and come back after Unblock', () async {
    container
      ..listen(eventsListProvider, (_, _) {})
      ..listen(runwaysProvider, (_, _) {});
    final events = (await container.read(eventsListProvider.future)).items;
    final host = events.first.host;
    final hosted = <String>{
      for (final e in events)
        if (e.host == host) e.id,
    };
    final runways = (await container.read(runwaysProvider.future)).items;
    final streamHost = runways.first.host;
    // Read before the block: both lists show the hosts.
    expect(hosted, isNotEmpty);
    expect(runways.map((s) => s.host), contains(streamHost));

    final actions = container.read(blockActionsProvider.notifier);
    await actions.block(host);
    await actions.block(streamHost);
    await _settle();
    expect(
      (await container.read(
        eventsListProvider.future,
      )).items.map((e) => e.id).toSet().intersection(hosted),
      isEmpty,
      reason: "the blocked host's events still list",
    );
    expect(
      (await container.read(runwaysProvider.future)).items.map((s) => s.host),
      isNot(contains(streamHost)),
    );
    expect(
      () => container.read(eventDetailProvider(hosted.first).future),
      throwsA(isA<NotFoundError>()),
    );

    await actions.unblock(host);
    await _settle();
    expect(
      (await container.read(eventsListProvider.future)).items.map((e) => e.id),
      containsAll(hosted),
    );
  });

  test('a block cuts the person from the cards already on screen before any '
      'reload, and an unblock lets them back', () async {
    container.listen(homeFeedListProvider(FeedTab.forYou), (_, _) {});
    final pages = await container.read(
      homeFeedListProvider(FeedTab.forYou).future,
    );
    final author = _feedAuthors(pages).first;

    final actions = container.read(blockActionsProvider.notifier);
    await actions.block(author);
    expect(container.read(blockedAuthorsProvider), contains(author));
    // Read at once, with the reload the block started still in flight.
    final shown = homeFeedWithoutBlocked(
      container.read(homeFeedListProvider(FeedTab.forYou)),
      container.read(blockedAuthorsProvider),
    );
    expect(_feedAuthors(shown.value!), isNot(contains(author)));

    await actions.unblock(author);
    expect(container.read(blockedAuthorsProvider), isEmpty);
    await _settle();
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.forYou).future),
      ),
      contains(author),
    );
  });

  test('a block takes the person off every mounted list at once, and an '
      'unblock brings them back', () async {
    // Mounted surfaces, as the shell keeps every branch mounted.
    container
      ..listen(homeFeedListProvider(FeedTab.following), (_, _) {})
      ..listen(homeFeedListProvider(FeedTab.forYou), (_, _) {})
      ..listen(homeStoryTrayProvider, (_, _) {})
      ..listen(reelsListProvider(ReelsTab.reels), (_, _) {})
      ..listen(blockedAccountsProvider, (_, _) {});
    final home = _feedPosts(
      await container.read(homeFeedListProvider(FeedTab.following).future),
    );
    final target = home.first.designer.username;
    final reels = await container.read(
      reelsListProvider(ReelsTab.reels).future,
    );
    final reelAuthor = reels.items.first.designer;
    final tray = await container.read(homeStoryTrayProvider.future);
    final storyAuthor = tray
        .firstWhere((e) => e.ad == null && e.liveStreamId == null)
        .username;

    // Read before the block: each list shows the person, so their absence
    // later is the block and not a list that never had them.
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
    expect(
      (await container.read(blockedAccountsProvider.future)).items,
      isEmpty,
    );

    final actions = container.read(blockActionsProvider.notifier);
    await actions.block(
      target,
      from: ReportSubject(ReportSubjectKind.post, home.first.id),
    );
    await actions.block(reelAuthor);
    await actions.block(storyAuthor);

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
      )).items.map((r) => r.designer),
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
      )).items.map((a) => a.username),
      containsAll(<String>[target, reelAuthor, storyAuthor]),
    );
    // The block carries where it was made, for the staff signal.
    expect(safety.blockSources.first.from?.kind, ReportSubjectKind.post);

    await actions.unblock(target);
    expect(
      _feedAuthors(
        await container.read(homeFeedListProvider(FeedTab.following).future),
      ),
      contains(target),
    );
    expect(
      (await container.read(
        blockedAccountsProvider.future,
      )).items.map((a) => a.username),
      isNot(contains(target)),
    );
  });

  test('a blocked reposter leaves the "Reposted by" row; the post stays, as '
      'the API attributes it', () async {
    const reposter = FeedRepositoryFake.reposter;
    container.listen(homeFeedListProvider(FeedTab.following), (_, _) {});
    final before = await container.read(
      homeFeedListProvider(FeedTab.following).future,
    );
    expect(_reposters(before), contains(reposter.name));
    final reposted = before.items
        .whereType<FeedPostItem>()
        .firstWhere((i) => i.repostedBy == reposter.name)
        .post;

    await container
        .read(blockActionsProvider.notifier)
        .block(reposter.username);
    final after = await container.read(
      homeFeedListProvider(FeedTab.following).future,
    );
    expect(_reposters(after), isNot(contains(reposter.name)));
    if (reposted.designer.username != reposter.username) {
      expect(
        after.items.whereType<FeedPostItem>().map((i) => i.post.id),
        contains(reposted.id),
      );
    }

    await container
        .read(blockActionsProvider.notifier)
        .unblock(reposter.username);
    expect(
      _reposters(
        await container.read(homeFeedListProvider(FeedTab.following).future),
      ),
      contains(reposter.name),
    );
  });

  test("the For You feed, Explore, a look's comments, the profile, the "
      'following set and the inbox drop the blocked person', () async {
    final forYou = homeFeedListProvider(FeedTab.forYou);
    final explore = exploreViewModelProvider(const ExploreArgs());
    container
      ..listen(forYou, (_, _) {})
      ..listen(explore, (_, _) {})
      ..listen(viewerFollowingSetProvider, (_, _) {})
      ..listen(inboxProvider, (_, _) {});

    final curated = _feedPosts(await container.read(forYou.future));
    final designer = curated.first.designer.username;
    // A look with a comment by someone other than its designer.
    String? postId;
    String? commenter;
    for (final p in (await container.read(explore.future)).items) {
      final cs = await container.read(commentsViewModelProvider(p.id).future);
      final other = cs.items
          .where((c) => c.author.username != p.designer.username)
          .firstOrNull;
      if (other != null) {
        postId = p.id;
        commenter = other.author.username;
        break;
      }
    }
    expect(postId, isNotNull, reason: 'the seed has a commented look');
    final comments = commentsViewModelProvider(postId!);
    final profile = publicProfileViewModelProvider(designer);
    container
      ..listen(comments, (_, _) {})
      ..listen(profile, (_, _) {});
    final following = await container.read(viewerFollowingSetProvider.future);
    final followed = following.first;
    final direct = sampleConversations.firstWhere(
      (c) => c.kind == SampleConversationKind.direct,
    );
    final chatWith = direct.members.first;

    expect(curated.map((p) => p.designer.username), contains(designer));
    expect(
      (await container.read(
        explore.future,
      )).items.map((p) => p.designer.username),
      contains(designer),
    );
    expect(
      (await container.read(
        comments.future,
      )).items.map((c) => c.author.username),
      contains(commenter),
    );
    expect((await container.read(profile.future)).username, designer);
    expect(following, contains(followed));
    expect(
      (await container.read(inboxProvider.future)).items.map((c) => c.id),
      contains(direct.id),
    );

    final actions = container.read(blockActionsProvider.notifier);
    for (final who in <String>{designer, commenter!, followed, chatWith}) {
      await actions.block(who);
    }
    await _settle();

    expect(
      _feedAuthors(await container.read(forYou.future)),
      isNot(contains(designer)),
    );
    expect(
      (await container.read(
        explore.future,
      )).items.map((p) => p.designer.username),
      isNot(contains(designer)),
    );
    expect(
      (await container.read(
        comments.future,
      )).items.map((c) => c.author.username),
      isNot(contains(commenter)),
    );
    expect(() => container.read(profile.future), throwsA(isA<NotFoundError>()));
    expect(
      await container.read(viewerFollowingSetProvider.future),
      isNot(contains(followed)),
    );
    expect(
      (await container.read(inboxProvider.future)).items.map((c) => c.id),
      isNot(contains(direct.id)),
    );
  });

  test("the own profile's Reposts and Tagged tabs drop the blocked "
      "designer's looks, and get them back after Unblock", () async {
    const me = 'kiki.adeyemi';
    ProfileTilesKey key(ProfileTab tab) => (username: me, tab: tab);
    container
      ..listen(profileTilesProvider(key(ProfileTab.reposts)), (_, _) {})
      ..listen(profileTilesProvider(key(ProfileTab.tagged)), (_, _) {});
    final home = _feedPosts(
      await container.read(homeFeedListProvider(FeedTab.following).future),
    );
    final designer = home
        .firstWhere((p) => p.designer.username != me)
        .designer
        .username;
    final theirs = <String>{
      for (final p in home)
        if (p.designer.username == designer) p.id,
    };
    Future<Set<String>> ids(ProfileTab tab) async => <String>{
      for (final t in (await container.read(
        profileTilesProvider(key(tab)).future,
      )).items)
        t.id,
    };
    const reposts = ProfileTab.reposts;
    const tagged = ProfileTab.tagged;

    // Read before the block, so their absence later is the block.
    expect(await ids(reposts), containsAll(theirs));
    expect(await ids(tagged), containsAll(theirs));

    final actions = container.read(blockActionsProvider.notifier);
    await actions.block(designer);
    await _settle();
    expect((await ids(reposts)).intersection(theirs), isEmpty);
    expect((await ids(tagged)).intersection(theirs), isEmpty);

    await actions.unblock(designer);
    await _settle();
    expect(await ids(reposts), containsAll(theirs));
    expect(await ids(tagged), containsAll(theirs));
  });

  test('every surface the post-block step declares re-reads on a block and '
      'on an unblock', () async {
    final post = _feedPosts(
      await container.read(homeFeedListProvider(FeedTab.following).future),
    ).first;
    final target = post.designer.username;
    final event = sampleEvents.first.id;
    final group = sampleConversations
        .firstWhere((c) => c.kind == SampleConversationKind.group)
        .id;

    // The declared fan-out of block_actions.dart, one mounted instance each.
    final surfaces = <String, ProviderListenable<Object?>>{
      'Home list tab': homeFeedListProvider(FeedTab.following),
      'story tray': homeStoryTrayProvider,
      'For You tab': homeFeedListProvider(FeedTab.forYou),
      'Explore': exploreViewModelProvider(const ExploreArgs()),
      'Discover Reels': discoverReelsProvider(''),
      'Reels': reelsListProvider(ReelsTab.reels),
      'Reel author tag': reelDesignerProvider(post.id),
      'post detail': postDetailViewModelProvider(post.id),
      'comment list': commentsViewModelProvider(post.id),
      'comment sheet': commentsForProvider(
        CommentsSubject(CommentsSubjectKind.post, post.id),
      ),
      'story group': storyGroupProvider(target),
      'public profile': publicProfileViewModelProvider(target),
      'own profile': profileViewModelProvider,
      'own profile Reels': profileTilesProvider((
        username: target,
        tab: ProfileTab.reels,
      )),
      'own profile Reposts': profileTilesProvider((
        username: target,
        tab: ProfileTab.reposts,
      )),
      'own profile Tagged': profileTilesProvider((
        username: target,
        tab: ProfileTab.tagged,
      )),
      'story viewers': storyViewersProvider(post.id),
      'ad advertiser line': adAdvertiserLineProvider(target),
      'follow list': followListProvider((
        username: target,
        kind: FollowListKind.followers,
      )),
      'following set': viewerFollowingSetProvider,
      'notifications': notificationsViewModelProvider,
      'notifications dot': homeUnreadNotificationsProvider,
      'inbox': inboxProvider,
      'requests': requestsProvider,
      'unread count': messagesUnreadCountProvider,
      'people': messagePeopleProvider(''),
      'group info': groupInfoProvider(group),
      'shared look': sharedPostProvider(post.id),
      'runways': runwaysProvider,
      'runway rail': runwayRailProvider,
      'events': eventsListProvider,
      'event page': eventDetailProvider(event),
      'guest list': guestListProvider((id: event, going: true)),
      'fashion week': fashionWeekDetailProvider(event),
      'fashion week events': weekEventsProvider(event),
      'live look': lookProvider(post.id),
      'Blocked Accounts': blockedAccountsProvider,
    };
    final reread = <String>{};
    for (final s in surfaces.entries) {
      container.listen<Object?>(s.value, (_, _) => reread.add(s.key));
    }
    await _settle();

    Future<List<String>> stale(Future<void> Function() change) async {
      reread.clear();
      await change();
      // A mounted screen reads its provider again on its next frame.
      for (final s in surfaces.values) {
        try {
          container.read(s);
        } on Object {
          // An error is a state the screen draws; it was still re-read.
        }
      }
      await _settle();
      return <String>[
        for (final name in surfaces.keys)
          if (!reread.contains(name)) name,
      ];
    }

    final actions = container.read(blockActionsProvider.notifier);
    expect(
      await stale(() => actions.block(target)),
      isEmpty,
      reason: 'these screens still list the blocked person after a block',
    );
    expect(
      await stale(() => actions.unblock(target)),
      isEmpty,
      reason: 'these screens still hide the person after an unblock',
    );
  });
}
