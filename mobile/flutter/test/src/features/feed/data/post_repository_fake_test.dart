import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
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

        // temi follows maisonadaora + yabathreadclub → 7 of the 11 posts.
        expect(feed, hasLength(7));
        expect(feed.map((post) => post.designer.username).toSet(), <String>{
          'maisonadaora',
          'yabathreadclub',
        });
        expect(
          feed.first.id,
          'post-adaora-lace-aso-ebi',
        ); // 1d — newest followed
        expect(feed.last.id, 'post-ytc-co-ord'); // 20d — oldest followed
      },
    );

    test('viewer engagement projects from the seeded like/save sets', () async {
      final repository = fake();
      final feed = await repository.homeFeed();
      final asooke = feed.singleWhere(
        (post) => post.id == 'post-ytc-ankara-bomber',
      );
      final bridal = feed.singleWhere((post) => post.id == 'post-ytc-varsity');

      expect(asooke.liked, isTrue);
      expect(asooke.saved, isFalse);
      expect(bridal.liked, isTrue);
      expect(bridal.saved, isTrue);
    });

    test('comment counts mirror the comment lists exactly (the web '
        'store invariant)', () async {
      final repository = fake();
      final explore = await repository.explore();

      expect(explore.posts, hasLength(31));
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
      var post = await repository.post('post-adaora-lace-aso-ebi');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);

      post = await repository.toggleLike('post-adaora-lace-aso-ebi');
      expect(post.liked, isTrue);
      expect(post.likeCount, 19);

      // The mutation is repository state, not a response-local echo.
      final feed = await repository.homeFeed();
      final fromFeed = feed.singleWhere(
        (p) => p.id == 'post-adaora-lace-aso-ebi',
      );
      expect(fromFeed.liked, isTrue);
      expect(fromFeed.likeCount, 19);

      post = await repository.toggleLike('post-adaora-lace-aso-ebi');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);
    });

    test('toggleSave flips the viewer save', () async {
      final repository = fake();
      var post = await repository.toggleSave('post-adaora-lace-aso-ebi');
      expect(post.saved, isTrue);
      post = await repository.toggleSave('post-adaora-lace-aso-ebi');
      expect(post.saved, isFalse);
    });

    test('toggleSave moves the save count by one each way', () async {
      final repository = fake();
      final before = (await repository.post(
        'post-adaora-lace-aso-ebi',
      )).saveCount;
      var post = await repository.toggleSave('post-adaora-lace-aso-ebi');
      expect(post.saveCount, before + 1);
      post = await repository.toggleSave('post-adaora-lace-aso-ebi');
      expect(post.saveCount, before);
    });

    test('addComment appends and bumps the count in lockstep', () async {
      final repository = fake();
      final before = await repository.post('post-adaora-ivory-mermaid');

      final comment = await repository.addComment(
        'post-adaora-ivory-mermaid',
        'Beautiful drape!',
      );
      expect(comment.author.username, 'temi.adeyemi');

      final after = await repository.post('post-adaora-ivory-mermaid');
      final comments = await repository.comments('post-adaora-ivory-mermaid');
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
      await repository.setFollow('iyabo.asooke', follow: true);
      var feed = await repository.homeFeed();
      expect(feed, hasLength(10)); // + iyabo's 3 posts

      await repository.setFollow('maisonadaora', follow: false);
      feed = await repository.homeFeed();
      expect(feed, hasLength(7)); // − adaora's 3
    });
  });

  group('explore (C3)', () {
    test('a query returns sectioned designers + posts', () async {
      final repository = fake();
      final results = await repository.explore(query: 'bridal');

      // adaora matches via her bio (web /designers?q= behavior).
      expect(
        results.designers.map((designer) => designer.username),
        contains('maisonadaora'),
      );
      expect(
        results.posts.map((post) => post.id),
        containsAll(<String>[
          'post-adaora-ivory-mermaid',
          'post-adaora-blush-ballgown',
        ]),
      );
    });

    test('near-me re-RANKS (city > state > country), never filters', () async {
      final repository = fake();

      // Recency order: the Abuja atelier post (0.3d) leads.
      final recency = await repository.explore();
      expect(recency.posts.first.id, 'post-aisha-linen-kaftan');

      // Near me (temi is Lagos): aisha re-ranks below every Lagos
      // designer but is still present — ranking, not a gate.
      final nearMe = await repository.explore(nearMe: true);
      expect(nearMe.posts, hasLength(31));
      expect(nearMe.posts.first.id, 'post-adaora-lace-aso-ebi');
      final ids = nearMe.posts.map((post) => post.id).toList();
      final aisha = ids.indexOf('post-aisha-linen-kaftan');
      for (final post in nearMe.posts) {
        if (<String>{
          'maisonadaora',
          'yabathreadclub',
        }.contains(post.designer.username)) {
          expect(ids.indexOf(post.id), lessThan(aisha), reason: post.id);
        }
      }
    });

    test('tag chips filter by style tag', () async {
      final repository = fake();
      final results = await repository.explore(tag: 'bridal');
      final ids = results.posts.map((post) => post.id);
      expect(
        ids,
        containsAll(<String>[
          'post-adaora-ivory-mermaid',
          'post-adaora-blush-ballgown',
        ]),
      );
      expect(ids, isNot(contains('post-ytc-varsity')));
    });

    test('a category answers the server rules: Men keeps men posts and '
        'unisex, never women posts', () async {
      final repository = fake();
      Future<List<String>> ids(String category) async => <String>[
        for (final post in (await repository.explore(category: category)).posts)
          post.id,
      ];

      final men = await ids('men');
      expect(
        men,
        containsAll(<String>[
          'post-iyabo-agbada-royal',
          'post-iyabo-wedding-agbada',
          'post-kemi-groomsmen',
          'post-marchetti-navy-suit',
          // unisex matches both
          'post-ytc-varsity',
        ]),
      );
      expect(
        men,
        isNot(
          anyOf(
            contains('post-adaora-ivory-mermaid'),
            contains('post-ifeoma-red-gown'),
            contains('post-kemi-bridal-gown'),
          ),
        ),
      );

      final women = await ids('women');
      expect(
        women,
        containsAll(<String>[
          'post-adaora-ivory-mermaid',
          'post-ifeoma-silk-slip',
          'post-ytc-varsity',
        ]),
      );
      expect(women, isNot(contains('post-iyabo-agbada-royal')));

      expect(
        await ids('ankara'),
        unorderedEquals(<String>['post-ytc-co-ord', 'post-ytc-ankara-bomber']),
      );
      expect(
        await ids('aso_oke'),
        <String>['post-iyabo-asooke-jacket'],
      );
      expect(await ids('lagos'), contains('post-adaora-ivory-mermaid'));
      expect(await ids('lagos'), isNot(contains('post-aisha-linen-kaftan')));
    });

    test('an audience tag wins over the older typed tags', () async {
      final repository = fake();
      final created = await repository.createPost(
        caption: 'A groomsmen suit',
        media: const <PostMedia>[PostMedia(url: '/a.jpg', altText: 'a')],
        styleTags: const <String>['women', 'groomsmen'],
      );
      final men = await repository.explore(category: 'men');
      expect(men.posts.map((p) => p.id), isNot(contains(created.id)));
      final women = await repository.explore(category: 'women');
      expect(women.posts.map((p) => p.id), contains(created.id));
    });

    test('follow state rides the designer rows', () async {
      final repository = fake();
      var results = await repository.explore(query: 'adaora');
      expect(results.designers.single.viewerFollows, isTrue);

      await repository.setFollow('maisonadaora', follow: false);
      results = await repository.explore(query: 'adaora');
      expect(results.designers.single.viewerFollows, isFalse);
    });
  });

  group('profiles & social lists (C9/C12 — web store parity)', () {
    test('the follower lists mirror the seed graph exactly (adaora 8 · '
        'iyabo 4 · yaba 6 · aisha 1)', () async {
      final repository = fake();

      expect(await repository.followersOf('maisonadaora'), hasLength(8));
      expect(await repository.followersOf('iyabo.asooke'), hasLength(4));
      expect(await repository.followersOf('yabathreadclub'), hasLength(6));
      expect(await repository.followersOf('aisha.garba.atelier'), hasLength(1));
    });

    test('publicProfile counts NEVER disagree with the lists (the web '
        'P1 realism invariant), before and after a morph', () async {
      final repository = fake();

      var profile = await repository.publicProfile('maisonadaora');
      expect(
        profile.followersCount,
        (await repository.followersOf('maisonadaora')).length,
      );
      expect(profile.viewerFollows, isTrue);
      expect(profile.postsCount, 3);
      expect(profile.bio, contains('Bridal'));

      await repository.setFollow('maisonadaora', follow: false);
      profile = await repository.publicProfile('maisonadaora');
      final followers = await repository.followersOf('maisonadaora');
      expect(profile.followersCount, followers.length);
      expect(profile.followersCount, 7);
      expect(profile.viewerFollows, isFalse);
      expect(
        followers.map((row) => row.username),
        isNot(contains('temi.adeyemi')),
      );

      await repository.setFollow('maisonadaora', follow: true);
      expect(
        (await repository.publicProfile('maisonadaora')).followersCount,
        8,
      );
    });

    test('followingOf walks the graph for any account', () async {
      final repository = fake();
      final following = await repository.followingOf('temi.adeyemi');

      expect(following.map((row) => row.username), <String>[
        'maisonadaora',
        'yabathreadclub',
      ]);
      expect(following.every((row) => row.isDesigner), isTrue);
      expect(following.every((row) => row.viewerFollows), isTrue);

      // Community accounts resolve too (ifeoma follows 3 designers).
      expect(await repository.followingOf('hessa.almarri'), hasLength(3));
    });

    test('community accounts render as plain UserRows (no follow '
        'morph target)', () async {
      final repository = fake();
      final followers = await repository.followersOf('maisonadaora');
      final ada = followers.singleWhere((row) => row.username == 'chloe.mr');

      expect(ada.displayName, 'Chloe Mensah-Roberts');
      expect(ada.isDesigner, isFalse);
      expect(ada.viewerFollows, isFalse);
    });

    test('a non-designer public profile carries no designer block', () async {
      final repository = fake();
      final profile = await repository.publicProfile('hessa.almarri');

      expect(profile.isDesigner, isFalse);
      expect(profile.displayName, 'Hessa Al Marri');
      expect(profile.postsCount, 0);
      expect(profile.followersCount, 0);
      expect(profile.followingCount, 3);
    });

    test('postsBy is the designer grid, newest first', () async {
      final repository = fake();
      final posts = await repository.postsBy('maisonadaora');

      expect(posts, hasLength(3));
      expect(
        posts.every((post) => post.designer.username == 'maisonadaora'),
        isTrue,
      );
      expect(posts.first.createdAt.isAfter(posts.last.createdAt), isTrue);
    });

    test('savedPosts projects the viewer set and tracks toggles', () async {
      final repository = fake();
      expect(await repository.savedPosts(), hasLength(2));

      await repository.toggleSave('post-ytc-ankara-bomber');
      final saved = await repository.savedPosts();
      expect(saved, hasLength(3));
      expect(saved.every((post) => post.saved), isTrue);
    });

    test('unknown usernames throw (the C9 not-found state)', () async {
      expect(() => fake().publicProfile('nobody.here'), throwsStateError);
    });
  });

  test('a prod bundle (no dev seeds) degrades to empty domains', () async {
    final repository = PostRepositoryFake(bundle: _EmptyAssetBundle());
    expect(await repository.homeFeed(), isEmpty);
    expect((await repository.explore()).posts, isEmpty);
  });

  group('failNext seam (CLASS 4)', () {
    test('an armed failure throws once from the next mutation, then the '
        'seam disarms', () async {
      final repository = fake()..failNext = Exception('server 500');

      await expectLater(
        repository.toggleLike('post-adaora-lace-aso-ebi'),
        throwsException,
      );
      // Nothing mutated on the failed call…
      final post = await repository.post('post-adaora-lace-aso-ebi');
      expect(post.liked, isFalse);
      expect(post.likeCount, 18);

      // …and the seam is disarmed: the retry succeeds.
      final retried = await repository.toggleLike('post-adaora-lace-aso-ebi');
      expect(retried.liked, isTrue);
    });

    test('every mutating surface honours the seam', () async {
      final repository = fake();
      final mutations = <String, Future<void> Function()>{
        'toggleLike': () => repository.toggleLike('post-adaora-lace-aso-ebi'),
        'toggleSave': () => repository.toggleSave('post-adaora-lace-aso-ebi'),
        'setFollow': () => repository.setFollow('iyabo.asooke', follow: true),
        'addComment': () =>
            repository.addComment('post-adaora-lace-aso-ebi', 'hi'),
        'toggleCommentLike': () => repository.toggleCommentLike('cmt-asooke-1'),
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
        await before.toggleLike('post-adaora-lace-aso-ebi');
        await before.toggleSave('post-adaora-lace-aso-ebi');
        await before.setFollow('iyabo.asooke', follow: true);
        // Un-mutations persist too — the overlay is the whole truth.
        await before.toggleLike(
          'post-ytc-ankara-bomber',
        ); // seed-liked → unliked

        // "Restart": a fresh fake over the same key-value store.
        final after = PostRepositoryFake(
          now: () => DateTime.utc(2026, 7, 22, 12),
          persistence: persistence,
        );
        final restored = await after.post('post-adaora-lace-aso-ebi');
        expect(restored.liked, isTrue);
        expect(restored.saved, isTrue);
        final unliked = await after.post('post-ytc-ankara-bomber');
        expect(unliked.liked, isFalse);

        // The follow graph restored: iyabo.asooke's posts join the feed and the
        // C12/profile counts read the same truth.
        final feed = await after.homeFeed();
        expect(
          feed.map((post) => post.designer.username).toSet(),
          contains('iyabo.asooke'),
        );
        final profile = await after.publicProfile('iyabo.asooke');
        expect(profile.viewerFollows, isTrue);
      },
    );

    test('with no persisted overlay the seed defaults hold', () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      final repository = PostRepositoryFake(
        now: () => DateTime.utc(2026, 7, 22, 12),
        persistence: PersistenceService(),
      );
      final post = await repository.post('post-ytc-ankara-bomber');
      expect(post.liked, isTrue); // the seeded like set
      expect(await repository.homeFeed(), hasLength(7));
    });
  });
  group('tag suggestions (R120)', () {
    PostMedia photo(String name) =>
        PostMedia(url: '/social/looks/$name.jpg', altText: name);

    test('the words the caption and picture names share with the vocabulary '
        'become tags, and the audience follows them', () async {
      final repository = fake();
      final suggestion = await repository.suggestTags(
        media: <PostMedia>[
          photo('iyabo-agbada-royal'),
          photo('aisha-linen-kaftan'),
        ],
        caption: 'Relaxed fit, made to your measurements.',
      );
      expect(suggestion.audience, PostAudience.men);
      expect(suggestion.tags, <String>['agbada', 'kaftan', 'linen']);
      expect(suggestion.vocabulary, TagVocabulary.standard);
    });

    test('words for both audiences read Unisex, none read no audience, and '
        'a suggestion carries six tags at most', () async {
      final repository = fake();
      final both = await repository.suggestTags(
        media: <PostMedia>[photo('look')],
        caption: 'An agbada and a gown',
      );
      expect(both.audience, PostAudience.unisex);

      final none = await repository.suggestTags(
        media: <PostMedia>[photo('look')],
        caption: 'Hello there',
      );
      expect(none.audience, isNull);
      expect(none.tags, isEmpty);

      final many = await repository.suggestTags(
        media: <PostMedia>[photo('look')],
        caption:
            'dress gown suit agbada kaftan skirt blouse trousers jacket coat',
      );
      expect(many.tags, hasLength(6));
    });

    test('the tags a post is published with are kept on it', () async {
      final repository = fake();
      final created = await repository.createPost(
        caption: 'A look',
        media: <PostMedia>[photo('look')],
        styleTags: const <String>['women', 'dress'],
      );
      expect(created.styleTags, <String>['women', 'dress']);
      final stored = await repository.post(created.id);
      expect(stored.styleTags, <String>['women', 'dress']);
    });
  });

  group('upload gate (docs/flows/upload-gate.md)', () {
    const media = <PostMedia>[
      PostMedia(url: '/social/looks/adaora-lace-aso-ebi.jpg', altText: 'a'),
      PostMedia(url: '/social/looks/iyabo-agbada-royal.jpg', altText: 'b'),
      PostMedia(url: '/social/looks/aisha-linen-kaftan.jpg', altText: 'c'),
    ];

    test('createPost refuses the first refused photo, names its index and '
        'publishes nothing', () async {
      final repository = fake()
        ..gateRefusals['/social/looks/aisha-linen-kaftan.jpg'] =
            const MediaRefusal(code: 'refused_unsafe', message: 'No.')
        ..gateRefusals['/social/looks/iyabo-agbada-royal.jpg'] =
            const MediaRefusal(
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
        ..gateRefusals['/social/looks/ytc-tee-pack.jpg'] = const MediaRefusal(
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
        ..gateRefusals['/social/looks/iyabo-agbada-royal.jpg'] =
            const MediaRefusal(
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
        ..gateRefusals['/social/looks/iyabo-agbada-royal.jpg'] =
            const MediaRefusal(
              code: 'refused_unsure',
              message: 'Not sure.',
              appealToken: 'tok',
            )
        ..failNext = Exception('down');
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
