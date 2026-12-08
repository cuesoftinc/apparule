import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/sample/sample_conversations.dart';
import 'package:apparule/src/core/sample/sample_events.dart';
import 'package:apparule/src/features/feed/data/feed_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/comments_sheet.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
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

  late BlockingServer server;
  late BlockingSafety safety;
  late ProviderContainer container;

  setUp(() {
    final world = BlockingWorld();
    server = world.server;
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
      ),
    );
    addTearDown(container.dispose);
  });

  test('a block takes the person off every mounted list at once, and an '
      'unblock brings them back', () async {
    // Mounted surfaces, as the shell keeps every branch mounted.
    container
      ..listen(homeFeedViewModelProvider, (_, _) {})
      ..listen(homeFeedListProvider(FeedTab.following), (_, _) {})
      ..listen(homeFeedListProvider(FeedTab.forYou), (_, _) {})
      ..listen(homeStoryTrayProvider, (_, _) {})
      ..listen(reelsListProvider(ReelsTab.reels), (_, _) {})
      ..listen(blockedAccountsProvider, (_, _) {});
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

  test("the curated feed, Explore, a look's comments, the profile, the "
      'following set and the inbox drop the blocked person', () async {
    final forYou = curatedFeedViewModelProvider(FeedTab.forYou);
    final explore = exploreViewModelProvider();
    container
      ..listen(forYou, (_, _) {})
      ..listen(explore, (_, _) {})
      ..listen(viewerFollowingSetProvider, (_, _) {})
      ..listen(inboxProvider, (_, _) {});

    final curated = await container.read(forYou.future);
    final designer = curated.first.designer.username;
    // A look with a comment by someone other than its designer.
    String? postId;
    String? commenter;
    for (final p in (await container.read(explore.future)).posts) {
      final cs = await container.read(commentsViewModelProvider(p.id).future);
      final other = cs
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
      )).posts.map((p) => p.designer.username),
      contains(designer),
    );
    expect(
      (await container.read(comments.future)).map((c) => c.author.username),
      contains(commenter),
    );
    expect((await container.read(profile.future)).profile.username, designer);
    expect(following, contains(followed));
    expect(
      (await container.read(inboxProvider.future)).map((c) => c.id),
      contains(direct.id),
    );

    final actions = container.read(blockActionsProvider.notifier);
    for (final who in <String>{designer, commenter!, followed, chatWith}) {
      await actions.block(who);
    }
    await _settle();

    expect(
      (await container.read(forYou.future)).map((p) => p.designer.username),
      isNot(contains(designer)),
    );
    expect(
      (await container.read(
        explore.future,
      )).posts.map((p) => p.designer.username),
      isNot(contains(designer)),
    );
    expect(
      (await container.read(comments.future)).map((c) => c.author.username),
      isNot(contains(commenter)),
    );
    expect(() => container.read(profile.future), throwsA(isA<NotFoundError>()));
    expect(
      await container.read(viewerFollowingSetProvider.future),
      isNot(contains(followed)),
    );
    expect(
      (await container.read(inboxProvider.future)).map((c) => c.id),
      isNot(contains(direct.id)),
    );
  });

  test('every surface the post-block step declares re-reads on a block and '
      'on an unblock', () async {
    final home = await container.read(homeFeedViewModelProvider.future);
    final post = home.posts.first;
    final target = post.designer.username;
    final event = sampleEvents.first.id;
    final group = sampleConversations
        .firstWhere((c) => c.kind == SampleConversationKind.group)
        .id;

    // The declared fan-out of block_actions.dart, one mounted instance each.
    final surfaces = <String, ProviderListenable<Object?>>{
      'Home': homeFeedViewModelProvider,
      'Home list tab': homeFeedListProvider(FeedTab.following),
      'story tray': homeStoryTrayProvider,
      'curated feed': curatedFeedViewModelProvider(FeedTab.forYou),
      'Explore': exploreViewModelProvider(),
      'Discover Reels': discoverReelsProvider(''),
      'Reels': reelsListProvider(ReelsTab.reels),
      'post detail': postDetailViewModelProvider(post.id),
      'comment list': commentsViewModelProvider(post.id),
      'comment sheet': commentsForProvider(
        CommentsSubject(CommentsSubjectKind.post, post.id),
      ),
      'story group': storyGroupProvider(target),
      'public profile': publicProfileViewModelProvider(target),
      'own profile': profileViewModelProvider,
      'follow list': followListProvider(
        username: target,
        kind: FollowListKind.followers,
      ),
      'following set': viewerFollowingSetProvider,
      'notifications': notificationsViewModelProvider,
      'notifications dot': homeUnreadNotificationsProvider,
      'inbox': inboxProvider,
      'requests': requestsProvider,
      'unread count': messagesUnreadCountProvider,
      'people': messagePeopleProvider(''),
      'group info': groupInfoProvider(group),
      'runways': runwaysProvider,
      'runway rail': runwayRailProvider,
      'events': eventsListProvider,
      'event page': eventDetailProvider(event),
      'guest list': guestListProvider((id: event, going: true)),
      'fashion week': fashionWeekDetailProvider(event),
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
