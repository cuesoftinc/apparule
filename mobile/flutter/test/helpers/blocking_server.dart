import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_conversations.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';

/// The accounts the server hides from this viewer: what the API does once a
/// block lands (flows/trust-safety.md §3). The stand-ins below read it the way
/// the API's lists do, so a surface that is not re-read keeps the stale row.
class BlockingServer {
  final Set<String> blocked = <String>{};
  bool hides(String username) => blocked.contains(username);
}

class BlockingSafety extends SafetyRepositoryFake {
  BlockingSafety(this.server);

  final BlockingServer server;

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

/// Posts, comments, profiles and the follow graph as the API answers them:
/// a hidden account's looks, comments, profile and follow edges are gone.
class BlockingPosts extends PostRepositoryFake {
  BlockingPosts(this.server) : super(now: () => DateTime.utc(2026, 7, 22, 12));

  final BlockingServer server;

  bool _shown(Post p) => !server.hides(p.designer.username);

  @override
  Future<List<Post>> homeFeed() async =>
      (await super.homeFeed()).where(_shown).toList();

  @override
  Future<PagedPage<Post>> explorePage({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
    String? cursor,
  }) async {
    final all = await super.explorePage(
      query: query,
      tag: tag,
      category: category,
      nearMe: nearMe,
      cursor: cursor,
    );
    return PagedPage<Post>(
      all.items.where(_shown).toList(),
      all.nextCursor,
    );
  }

  /// What the API answers for a profile's Reposts and Tagged tabs: other
  /// designers' looks, less the ones by an account the viewer blocked
  /// (glue_feed.go). The sample fake lists none, so these stand in.
  Future<List<Post>> _othersLooks(String username) async => <Post>[
    for (final p in await super.homeFeed())
      if (p.designer.username != username && _shown(p)) p,
  ];

  @override
  Future<PagedPage<Post>> repostsPage(
    String username, {
    String? cursor,
  }) async => PagedPage<Post>(await _othersLooks(username));

  @override
  Future<PagedPage<Post>> taggedPage(String username, {String? cursor}) async =>
      PagedPage<Post>(await _othersLooks(username));

  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) async {
    final page = await super.commentsPage(postId, cursor: cursor);
    return PagedPage<PostComment>(<PostComment>[
      for (final c in page.items)
        if (!server.hides(c.author.username)) c,
    ], page.nextCursor);
  }

  @override
  Future<PublicProfile> publicProfile(String username) async {
    if (server.hides(username)) {
      throw NotFoundError('Profile not found: $username');
    }
    return super.publicProfile(username);
  }

  @override
  Future<List<UserSummary>> followingOf(String username) async =>
      (await super.followingOf(
        username,
      )).where((u) => !server.hides(u.username)).toList();

  @override
  Future<List<UserSummary>> followersOf(String username) async =>
      (await super.followersOf(
        username,
      )).where((u) => !server.hides(u.username)).toList();
}

class BlockingReels extends ReelRepositoryFake {
  BlockingReels(this.server);

  final BlockingServer server;

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) async {
    final all = await super.reelsPage(following: following, cursor: cursor);
    return PagedPage<Reel>(
      all.items.where((r) => !server.hides(r.designer)).toList(),
      all.nextCursor,
    );
  }
}

class BlockingStories extends StoryRepositoryFake {
  BlockingStories(this.server);

  final BlockingServer server;

  @override
  Future<List<StoryTrayEntry>> tray() async =>
      (await super.tray()).where((e) => !server.hides(e.username)).toList();
}

/// Live streams as the API answers them: a blocked host's stream is gone
/// from Live Now and reads as not found (flows/trust-safety.md §3).
class BlockingLive extends LiveRepositoryFake {
  BlockingLive(this.server);

  final BlockingServer server;

  @override
  Future<List<LiveStream>> liveNow() async =>
      (await super.liveNow()).where((s) => !server.hides(s.host)).toList();

  @override
  Future<LiveStream> stream(String id) async {
    final s = await super.stream(id);
    if (server.hides(s.host)) throw NotFoundError('Stream not found: $id');
    return s;
  }
}

/// Events as the API answers them: a blocked host's events leave every list
/// and read as not found.
class BlockingEvents extends EventRepositoryFake {
  BlockingEvents(this.server);

  final BlockingServer server;

  @override
  Future<List<Event>> events({String? fashionWeekId}) async =>
      (await super.events(
        fashionWeekId: fashionWeekId,
      )).where((e) => !server.hides(e.host)).toList();

  @override
  Future<Event> event(String id) async {
    final e = await super.event(id);
    if (server.hides(e.host)) throw NotFoundError('Event not found: $id');
    return e;
  }
}

/// The inbox as the API answers it: a direct chat with a blocked person
/// disappears for the blocker (flows/trust-safety.md §3).
class BlockingConversations extends ConversationRepositoryFake {
  BlockingConversations(this.server);

  final BlockingServer server;

  bool _shown(ConversationSummary c) {
    final sample = sampleConversations.where((s) => s.id == c.id).firstOrNull;
    return sample == null ||
        sample.kind != SampleConversationKind.direct ||
        !sample.members.any(server.hides);
  }

  @override
  Future<PagedPage<ConversationSummary>> inboxPage({String? cursor}) async {
    final page = await super.inboxPage(cursor: cursor);
    return PagedPage<ConversationSummary>(
      page.items.where(_shown).toList(),
      page.nextCursor,
    );
  }
}

/// The fake set wired to one [BlockingServer]: what the block tests and the
/// pictures of a block read, so both answer the way the API does.
class BlockingWorld {
  BlockingWorld() {
    safety = BlockingSafety(server);
    posts = BlockingPosts(server);
    reels = BlockingReels(server);
    stories = BlockingStories(server);
    conversations = BlockingConversations(server);
    live = BlockingLive(server);
    events = BlockingEvents(server);
    feed = FeedRepositoryFake(
      posts: posts,
      reels: reels,
      ads: AdsRepositoryFake(),
      hidden: server.hides,
    );
  }

  final BlockingServer server = BlockingServer();
  late final BlockingSafety safety;
  late final BlockingPosts posts;
  late final BlockingReels reels;
  late final BlockingStories stories;
  late final BlockingConversations conversations;
  late final BlockingLive live;
  late final BlockingEvents events;
  late final FeedRepositoryFake feed;
}
