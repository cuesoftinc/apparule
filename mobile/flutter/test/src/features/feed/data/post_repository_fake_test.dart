import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The seeded post fake carries the web mock narrative and the web
/// store's SEMANTICS: viewer projection, count mutation on toggle,
/// comment count == comment list, follow-derived feed/rail, near-me
/// tier re-rank (web/src/mocks/{seed,store}.ts parity).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  PostRepositoryFake fake() =>
      PostRepositoryFake(now: () => DateTime.utc(2026, 7, 22, 12));

  group('seed narrative (web parity)', () {
    test(
      'the home feed is the followed designers only, newest first', //
      () async {
        final repository = fake();
        final feed = await repository.homeFeed();

        // kiki follows amara.designs + maisonbisi → 7 of the 11 posts.
        expect(feed, hasLength(7));
        expect(
          feed.map((post) => post.designer.username).toSet(),
          <String>{'amara.designs', 'maisonbisi'},
        );
        expect(feed.first.id, 'post-print-couple'); // 1d — newest followed
        expect(feed.last.id, 'post-evening-gown'); // 20d — oldest followed
      },
    );

    test('viewer engagement projects from the seeded like/save sets', () async {
      final repository = fake();
      final feed = await repository.homeFeed();
      final asooke = feed.singleWhere((post) => post.id == 'post-asooke-set');
      final bridal = feed.singleWhere((post) => post.id == 'post-bridal-gown');

      expect(asooke.liked, isTrue);
      expect(asooke.saved, isFalse);
      expect(bridal.liked, isTrue);
      expect(bridal.saved, isTrue);
    });

    test('comment counts mirror the comment lists exactly (the web '
        'store invariant)', () async {
      final repository = fake();
      final explore = await repository.explore();

      expect(explore.posts, hasLength(11));
      for (final post in explore.posts) {
        final comments = await repository.comments(post.id);
        expect(
          comments,
          hasLength(post.commentCount),
          reason: '${post.id} count must match its comment list',
        );
      }
    });
  });

  group('engagement mutations', () {
    test('toggleLike moves the count and persists across reads', () async {
      final repository = fake();
      var post = await repository.post('post-print-couple');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);

      post = await repository.toggleLike('post-print-couple');
      expect(post.liked, isTrue);
      expect(post.likeCount, 19);

      // The mutation is repository state, not a response-local echo.
      final feed = await repository.homeFeed();
      final fromFeed = feed.singleWhere((p) => p.id == 'post-print-couple');
      expect(fromFeed.liked, isTrue);
      expect(fromFeed.likeCount, 19);

      post = await repository.toggleLike('post-print-couple');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);
    });

    test('toggleSave flips the viewer save', () async {
      final repository = fake();
      var post = await repository.toggleSave('post-print-couple');
      expect(post.saved, isTrue);
      post = await repository.toggleSave('post-print-couple');
      expect(post.saved, isFalse);
    });

    test('addComment appends and bumps the count in lockstep', () async {
      final repository = fake();
      final before = await repository.post('post-ankara-gown');

      final comment = await repository.addComment(
        'post-ankara-gown',
        'Beautiful drape!',
      );
      expect(comment.author.username, 'kiki.adeyemi');

      final after = await repository.post('post-ankara-gown');
      final comments = await repository.comments('post-ankara-gown');
      expect(after.commentCount, before.commentCount + 1);
      expect(comments, hasLength(after.commentCount));
      expect(comments.last.body, 'Beautiful drape!');
    });

    test('toggleCommentLike moves the heart + count', () async {
      final repository = fake();
      var comment = await repository.toggleCommentLike('cmt-1');
      expect(comment.liked, isTrue);
      expect(comment.likeCount, 5);
      comment = await repository.toggleCommentLike('cmt-1');
      expect(comment.liked, isFalse);
      expect(comment.likeCount, 4);
    });

    test('setFollow re-derives the feed from the graph', () async {
      final repository = fake();
      await repository.setFollow('tunde.o', follow: true);
      var feed = await repository.homeFeed();
      expect(feed, hasLength(10)); // + tunde's 3 posts

      await repository.setFollow('amara.designs', follow: false);
      feed = await repository.homeFeed();
      expect(feed, hasLength(7)); // − amara's 3
    });
  });

  group('story rail (MI-8)', () {
    test('rings light for <48h posts and dim once seen', () async {
      final repository = fake();
      var rail = await repository.storyRail();

      expect(rail, hasLength(2));
      final amara = rail.singleWhere(
        (entry) => entry.username == 'amara.designs',
      );
      final bisi = rail.singleWhere((entry) => entry.username == 'maisonbisi');
      expect(amara.unseen, isTrue); // print-couple is 1d old
      expect(amara.newestPostId, 'post-print-couple');
      expect(bisi.unseen, isFalse); // newest bisi post is 4d old

      await repository.markStorySeen('amara.designs');
      rail = await repository.storyRail();
      expect(
        rail.singleWhere((entry) => entry.username == 'amara.designs').unseen,
        isFalse,
      );
    });
  });

  group('explore (C3)', () {
    test('a query returns sectioned designers + posts', () async {
      final repository = fake();
      final results = await repository.explore(query: 'ankara');

      // amara matches via her bio (web /designers?q= behavior).
      expect(
        results.designers.map((designer) => designer.username),
        contains('amara.designs'),
      );
      expect(
        results.posts.map((post) => post.id),
        containsAll(<String>['post-ankara-gown', 'post-fabric-drop']),
      );
    });

    test('near-me re-RANKS (city > state > country), never filters', () async {
      final repository = fake();

      // Recency order: the Abuja atelier post (0.3d) leads.
      final recency = await repository.explore();
      expect(recency.posts.first.id, 'post-atelier-abuja');

      // Near me (kiki is Lagos): eniola re-ranks below every Lagos
      // designer but is still present — ranking, not a gate.
      final nearMe = await repository.explore(nearMe: true);
      expect(nearMe.posts, hasLength(11));
      expect(nearMe.posts.first.id, 'post-print-couple');
      expect(nearMe.posts.last.id, 'post-atelier-abuja');
    });

    test('tag chips filter by style tag', () async {
      final repository = fake();
      final results = await repository.explore(tag: 'bridal');
      expect(results.posts.map((post) => post.id), <String>[
        'post-bridal-gown',
      ]);
    });

    test('follow state rides the designer rows', () async {
      final repository = fake();
      var results = await repository.explore(query: 'amara');
      expect(results.designers.single.viewerFollows, isTrue);

      await repository.setFollow('amara.designs', follow: false);
      results = await repository.explore(query: 'amara');
      expect(results.designers.single.viewerFollows, isFalse);
    });
  });

  group('profiles & social lists (C9/C12 — web store parity)', () {
    test('the follower lists mirror the seed graph exactly (amara 8 · '
        'tunde 4 · bisi 6 · eniola 1)', () async {
      final repository = fake();

      expect(await repository.followersOf('amara.designs'), hasLength(8));
      expect(await repository.followersOf('tunde.o'), hasLength(4));
      expect(await repository.followersOf('maisonbisi'), hasLength(6));
      expect(await repository.followersOf('eniola.stitches'), hasLength(1));
    });

    test('publicProfile counts NEVER disagree with the lists (the web '
        'P1 realism invariant), before and after a morph', () async {
      final repository = fake();

      var profile = await repository.publicProfile('amara.designs');
      expect(
        profile.followersCount,
        (await repository.followersOf('amara.designs')).length,
      );
      expect(profile.viewerFollows, isTrue);
      expect(profile.postsCount, 3);
      expect(profile.bio, contains('Ankara'));

      await repository.setFollow('amara.designs', follow: false);
      profile = await repository.publicProfile('amara.designs');
      final followers = await repository.followersOf('amara.designs');
      expect(profile.followersCount, followers.length);
      expect(profile.followersCount, 7);
      expect(profile.viewerFollows, isFalse);
      expect(
        followers.map((row) => row.username),
        isNot(contains('kiki.adeyemi')),
      );

      await repository.setFollow('amara.designs', follow: true);
      expect(
        (await repository.publicProfile('amara.designs')).followersCount,
        8,
      );
    });

    test('followingOf walks the graph for any account', () async {
      final repository = fake();
      final following = await repository.followingOf('kiki.adeyemi');

      expect(
        following.map((row) => row.username),
        <String>['amara.designs', 'maisonbisi'],
      );
      expect(following.every((row) => row.isDesigner), isTrue);
      expect(following.every((row) => row.viewerFollows), isTrue);

      // Community accounts resolve too (zainab follows 3 designers).
      expect(await repository.followingOf('zainab.k'), hasLength(3));
    });

    test('community accounts render as plain UserRows (no follow '
        'morph target)', () async {
      final repository = fake();
      final followers = await repository.followersOf('amara.designs');
      final ada = followers.singleWhere((row) => row.username == 'ada.eze');

      expect(ada.displayName, 'Ada Eze');
      expect(ada.isDesigner, isFalse);
      expect(ada.viewerFollows, isFalse);
    });

    test('a non-designer public profile carries no designer block', () async {
      final repository = fake();
      final profile = await repository.publicProfile('zainab.k');

      expect(profile.isDesigner, isFalse);
      expect(profile.displayName, 'Zainab Kassim');
      expect(profile.postsCount, 0);
      expect(profile.followersCount, 0);
      expect(profile.followingCount, 3);
    });

    test('postsBy is the designer grid, newest first', () async {
      final repository = fake();
      final posts = await repository.postsBy('amara.designs');

      expect(posts, hasLength(3));
      expect(
        posts.every((post) => post.designer.username == 'amara.designs'),
        isTrue,
      );
      expect(
        posts.first.createdAt.isAfter(posts.last.createdAt),
        isTrue,
      );
    });

    test('likedPosts/savedPosts project the viewer sets and track '
        'toggles', () async {
      final repository = fake();
      expect(await repository.likedPosts(), hasLength(3));
      expect(await repository.savedPosts(), hasLength(2));

      await repository.toggleSave('post-asooke-set');
      final saved = await repository.savedPosts();
      expect(saved, hasLength(3));
      expect(saved.every((post) => post.saved), isTrue);
    });

    test('unknown usernames throw (the C9 not-found state)', () async {
      expect(
        () => fake().publicProfile('nobody.here'),
        throwsStateError,
      );
    });
  });

  test('a prod bundle (no dev seeds) degrades to empty domains', () async {
    final repository = PostRepositoryFake(bundle: _EmptyAssetBundle());
    expect(await repository.homeFeed(), isEmpty);
    expect(await repository.storyRail(), isEmpty);
    expect((await repository.explore()).posts, isEmpty);
  });

  group('failNext seam (CLASS 4)', () {
    test('an armed failure throws once from the next mutation, then the '
        'seam disarms', () async {
      final repository = fake()..failNext = Exception('server 500');

      await expectLater(
        repository.toggleLike('post-print-couple'),
        throwsException,
      );
      // Nothing mutated on the failed call…
      final post = await repository.post('post-print-couple');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);

      // …and the seam is disarmed: the retry succeeds.
      final retried = await repository.toggleLike('post-print-couple');
      expect(retried.liked, isTrue);
    });

    test('every mutating surface honours the seam', () async {
      final repository = fake();
      final mutations = <String, Future<void> Function()>{
        'toggleLike': () => repository.toggleLike('post-print-couple'),
        'toggleSave': () => repository.toggleSave('post-print-couple'),
        'setFollow': () => repository.setFollow('tunde.o', follow: true),
        'addComment': () => repository.addComment('post-print-couple', 'hi'),
        'toggleCommentLike': () => repository.toggleCommentLike('cmt-asooke-1'),
        'markStorySeen': () => repository.markStorySeen('amara.designs'),
      };
      for (final entry in mutations.entries) {
        repository.failNext = Exception('armed for ${entry.key}');
        await expectLater(
          entry.value(),
          throwsException,
          reason: '${entry.key} must honour failNext',
        );
      }
    });
  });

  group('persisted engagement (CLASS 1, D01 restart half)', () {
    test(
      'like/save/follow survive a restart via the persistence seam', //
      () async {
        SharedPreferences.setMockInitialValues(const <String, Object>{});
        final persistence = PersistenceService();

        final before = PostRepositoryFake(
          now: () => DateTime.utc(2026, 7, 22, 12),
          persistence: persistence,
        );
        await before.toggleLike('post-print-couple');
        await before.toggleSave('post-print-couple');
        await before.setFollow('tunde.o', follow: true);
        // Un-mutations persist too — the overlay is the whole truth.
        await before.toggleLike('post-asooke-set'); // seed-liked → unliked

        // "Restart": a fresh fake over the same key-value store.
        final after = PostRepositoryFake(
          now: () => DateTime.utc(2026, 7, 22, 12),
          persistence: persistence,
        );
        final restored = await after.post('post-print-couple');
        expect(restored.liked, isTrue);
        expect(restored.saved, isTrue);
        final unliked = await after.post('post-asooke-set');
        expect(unliked.liked, isFalse);

        // The follow graph restored: tunde.o's posts join the feed and the
        // C12/profile counts read the same truth.
        final feed = await after.homeFeed();
        expect(
          feed.map((post) => post.designer.username).toSet(),
          contains('tunde.o'),
        );
        final profile = await after.publicProfile('tunde.o');
        expect(profile.viewerFollows, isTrue);
      },
    );

    test('with no persisted overlay the seed defaults hold', () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final repository = PostRepositoryFake(
        now: () => DateTime.utc(2026, 7, 22, 12),
        persistence: PersistenceService(),
      );
      final post = await repository.post('post-asooke-set');
      expect(post.liked, isTrue); // the seeded like set
      expect(await repository.homeFeed(), hasLength(7));
    });
  });
  group('upload gate (docs/flows/upload-gate.md)', () {
    const media = <PostMedia>[
      PostMedia(url: '/demo/outfit-w16.jpg', altText: 'a'),
      PostMedia(url: '/demo/outfit-w17.jpg', altText: 'b'),
      PostMedia(url: '/demo/outfit-w18.jpg', altText: 'c'),
    ];

    test('createPost refuses the first refused photo, names its index and '
        'publishes nothing', () async {
      final repository = fake()
        ..gateRefusals['/demo/outfit-w18.jpg'] = const MediaRefusal(
          code: 'refused_unsafe',
          message: 'No.',
        )
        ..gateRefusals['/demo/outfit-w17.jpg'] = const MediaRefusal(
          code: 'refused_not_fashion',
          message: 'Not fashion.',
        );
      final before = (await repository.homeFeed()).length;

      await expectLater(
        repository.createPost(caption: 'x', media: media),
        throwsA(
          isA<MediaRefusedException>()
              .having((e) => e.index, 'index', 1)
              .having((e) => e.refusal.code, 'code', 'refused_not_fashion'),
        ),
      );
      expect(await repository.homeFeed(), hasLength(before));
    });

    test('an unrefused post still publishes', () async {
      final repository = fake()
        ..gateRefusals['/demo/outfit-w99.jpg'] = const MediaRefusal(
          code: 'refused_unsafe',
          message: 'No.',
        );
      final post = await repository.createPost(caption: 'ok', media: media);
      expect(post.caption, 'ok');
    });

    test('only an unsure refusal carries a token to ask for review', () {
      const unsure = MediaRefusal(
        code: 'refused_unsure',
        message: 'Not sure.',
        appealToken: 'tok',
      );
      const notFashion = MediaRefusal(
        code: 'refused_not_fashion',
        message: 'No.',
      );
      expect(unsure.canAskForReview, isTrue);
      expect(notFashion.canAskForReview, isFalse);
    });

    test('askForReview records the token once; asking again is not an '
        'error; an unknown token throws', () async {
      final repository = fake()
        ..gateRefusals['/demo/outfit-w17.jpg'] = const MediaRefusal(
          code: 'refused_unsure',
          message: 'Not sure.',
          appealToken: 'tok',
        );

      await repository.askForReview('tok');
      await repository.askForReview('tok');
      expect(repository.reviewRequests, <String>{'tok'});
      await expectLater(repository.askForReview('nope'), throwsStateError);
      expect(repository.reviewRequests, <String>{'tok'});
    });

    test('askForReview honours the failNext seam', () async {
      final repository = fake()
        ..gateRefusals['/demo/outfit-w17.jpg'] = const MediaRefusal(
          code: 'refused_unsure',
          message: 'Not sure.',
          appealToken: 'tok',
        );
      repository.failNext = Exception('down');
      await expectLater(repository.askForReview('tok'), throwsException);
      expect(repository.reviewRequests, isEmpty);
    });
  });

}

/// Simulates a prod bundle: every seed lookup is a missing asset.
class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}
