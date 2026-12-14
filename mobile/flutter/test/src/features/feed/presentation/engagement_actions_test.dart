import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/data/api_errors.dart' show NoAccessError;
import 'package:apparule/src/core/ui/profile_tabs.dart' show ProfileTab;
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/deleted_posts.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';

/// EngagementActions two-surface contract (CLASS 1 lock): ONE container,
/// keep-alive listeners on the mutated provider and EVERY declared
/// derivation — the Home Following list, postDetail(id), profile — one
/// mutation, all
/// rebuild with the new state. This is the shape the always-mounted
/// shell exercises on device (Riverpod 3 pauses, never disposes).
/// The C15 publish carries its own declared fan-out (feed + explore +
/// own-profile grid) — pinned by the `createPost` group below.
/// The posts on the Home list's loaded pages.
List<Post> _posts(HomeFeedPages pages) => <Post>[
  for (final item in pages.items)
    if (item is FeedPostItem) item.post,
];

final HomeFeedListProvider _following = homeFeedListProvider(FeedTab.following);

/// The ids on the own profile's Looks grid, read from its first page.
Future<List<String>> _lookIds(ProviderContainer container) async {
  final profile = await container.read(profileViewModelProvider.future);
  final tiles = await container.read(
    profileTilesProvider((
      username: profile!.profile.username,
      tab: ProfileTab.looks,
    )).future,
  );
  return <String>[for (final tile in tiles.items) tile.id];
}

Future<List<String>> _savedIds(ProviderContainer container) async {
  final profile = await container.read(profileViewModelProvider.future);
  final tiles = await container.read(
    profileTilesProvider((
      username: profile!.profile.username,
      tab: ProfileTab.saved,
    )).future,
  );
  return <String>[for (final tile in tiles.items) tile.id];
}

Future<Post> _raw(ProviderContainer container) =>
    container.read(postDetailViewModelProvider(_postId).future);

const _postId = 'post-adaora-lace-aso-ebi';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const postId = _postId;

  late ProviderContainer container;
  late int feedRebuilds;
  late int detailRebuilds;
  late int profileRebuilds;

  setUp(() async {
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: PostRepositoryFake(
          now: () => DateTime.utc(2026, 7, 22, 12),
        ),
      ),
    );
    addTearDown(container.dispose);

    feedRebuilds = 0;
    detailRebuilds = 0;
    profileRebuilds = 0;
    // Keep-alive listeners on every declared fan-out surface — the
    // paused-sibling stand-ins.
    container
      ..listen(_following, (previous, next) {
        if (next.hasValue) feedRebuilds++;
      })
      ..listen(postDetailViewModelProvider(postId), (previous, next) {
        if (next.hasValue) detailRebuilds++;
      })
      ..listen(profileViewModelProvider, (previous, next) {
        if (next.hasValue) profileRebuilds++;
      });

    // Settle the initial derivations.
    await container.read(_following.future);
    await container.read(postDetailViewModelProvider(postId).future);
    await container.read(profileViewModelProvider.future);
    feedRebuilds = 0;
    detailRebuilds = 0;
    profileRebuilds = 0;
  });

  test('setLiked: one mutation, all three surfaces re-derive', () async {
    await container
        .read(engagementActionsProvider.notifier)
        .setLiked(await _raw(container), on: true);

    final feed = _posts(await container.read(_following.future));
    final detail = await container.read(
      postDetailViewModelProvider(postId).future,
    );
    await container.read(profileViewModelProvider.future);

    final fromFeed = feed.singleWhere((post) => post.id == postId);
    expect(fromFeed.liked, isTrue);
    expect(fromFeed.likeCount, 19);
    expect(detail.liked, isTrue);

    expect(feedRebuilds, greaterThanOrEqualTo(1));
    expect(detailRebuilds, greaterThanOrEqualTo(1));
    expect(profileRebuilds, greaterThanOrEqualTo(1));
  });

  test('setSaved: the C9 saved-looks grid re-derives', () async {
    await container
        .read(engagementActionsProvider.notifier)
        .setSaved(await _raw(container), on: true);

    await container.read(profileViewModelProvider.future);
    final detail = await container.read(
      postDetailViewModelProvider(postId).future,
    );

    expect(detail.saved, isTrue);
    // The Saved looks list re-derives.
    expect(await _savedIds(container), contains(postId));
    expect(profileRebuilds, greaterThanOrEqualTo(1));
  });

  test(
    'addComment: the count echoes across feed and detail (D33)', //
    () async {
      final before = await container.read(
        postDetailViewModelProvider(postId).future,
      );

      await container
          .read(engagementActionsProvider.notifier)
          .addComment(postId, 'Beautiful drape!');

      final feed = _posts(await container.read(_following.future));
      final detail = await container.read(
        postDetailViewModelProvider(postId).future,
      );

      expect(detail.commentCount, before.commentCount + 1);
      expect(
        feed.singleWhere((post) => post.id == postId).commentCount,
        before.commentCount + 1,
      );
      expect(feedRebuilds, greaterThanOrEqualTo(1));
    },
  );

  test('a failed mutation leaves every surface at the old truth', () async {
    final repository =
        container.read(postRepositoryProvider) as PostRepositoryFake
          ..failNext = Exception('server 500');

    await expectLater(
      container
          .read(engagementActionsProvider.notifier)
          .setLiked(await _raw(container), on: true),
      throwsException,
    );

    final feed = _posts(await container.read(_following.future));
    expect(feed.singleWhere((post) => post.id == postId).liked, isFalse);
    expect(repository.failNext, isNull);
  });

  group('createPost (C15) — the declared create fan-out', () {
    const media = <PostMedia>[
      PostMedia(
        url: '/social/looks/adaora-lace-aso-ebi.jpg',
        altText: 'Outfit by Temitope',
      ),
    ];

    late ProviderContainer container;
    late PostRepositoryFake repository;
    late int feedRebuilds;
    late int exploreRebuilds;
    late int profileRebuilds;

    setUp(() async {
      repository = PostRepositoryFake(
        now: () => DateTime.utc(2026, 7, 22, 12),
        uploadDelay: Duration.zero,
      );
      container = ProviderContainer(
        overrides: fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
          postRepository: repository,
          // The designer perspective — the C9 first grid tab derives
          // from `postsBy(viewer)` only while the earnings side says
          // designer (the chooser's C15 gate).
          earningsRepository: EarningsRepositoryFake(
            viewer: 'maisonadaora',
            resolveDelay: Duration.zero,
          ),
        ),
      );
      addTearDown(container.dispose);

      feedRebuilds = 0;
      exploreRebuilds = 0;
      profileRebuilds = 0;
      container
        ..listen(_following, (previous, next) {
          if (next.hasValue) feedRebuilds++;
        })
        ..listen(exploreViewModelProvider(const ExploreArgs()), (
          previous,
          next,
        ) {
          if (next.hasValue) exploreRebuilds++;
        })
        ..listen(profileViewModelProvider, (previous, next) {
          if (next.hasValue) profileRebuilds++;
        });

      await container.read(_following.future);
      await container.read(
        exploreViewModelProvider(const ExploreArgs()).future,
      );
      await container.read(profileViewModelProvider.future);
      feedRebuilds = 0;
      exploreRebuilds = 0;
      profileRebuilds = 0;
    });

    test('one publish — the post appears on the feed AND the own-profile '
        'grid (and explore), every surface re-derived', () async {
      final created = await container
          .read(engagementActionsProvider.notifier)
          .createPost(
            caption: 'Fresh agbada drop',
            media: media,
            snapshotSessionId: 'ms-vault-latest',
          );

      final feed = _posts(await container.read(_following.future));
      final explore = await container.read(
        exploreViewModelProvider(const ExploreArgs()).future,
      );
      await container.read(profileViewModelProvider.future);

      // The two-surface acceptance: feed top + own-profile grid.
      expect(feed.first.id, created.id);
      expect(await _lookIds(container), contains(created.id));
      // Explore's recency grid gained it too (declared member #3).
      expect(explore.items.map((post) => post.id), contains(created.id));
      // The publish carries the vault snapshot ref (M-11 differentiator).
      expect(feed.first.snapshotSessionId, 'ms-vault-latest');

      expect(feedRebuilds, greaterThanOrEqualTo(1));
      expect(exploreRebuilds, greaterThanOrEqualTo(1));
      expect(profileRebuilds, greaterThanOrEqualTo(1));
    });

    test('a failed publish leaves every surface without the post', () async {
      repository.failNext = Exception('server 500');

      await expectLater(
        container
            .read(engagementActionsProvider.notifier)
            .createPost(caption: 'Never lands', media: media),
        throwsException,
      );

      final feed = _posts(await container.read(_following.future));
      expect(feed.map((post) => post.caption), isNot(contains('Never lands')));
      expect(repository.failNext, isNull);
    });
  });

  group('deletePost (F3-2) — the declared delete fan-out', () {
    const media = <PostMedia>[
      PostMedia(
        url: '/social/looks/adaora-lace-aso-ebi.jpg',
        altText: 'Outfit by Temitope',
      ),
    ];

    late ProviderContainer container;
    late PostRepositoryFake repository;

    setUp(() async {
      repository = PostRepositoryFake(
        now: () => DateTime.utc(2026, 7, 22, 12),
        uploadDelay: Duration.zero,
      );
      container = ProviderContainer(
        overrides: fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
          postRepository: repository,
          earningsRepository: EarningsRepositoryFake(
            viewer: 'maisonadaora',
            resolveDelay: Duration.zero,
          ),
        ),
      );
      addTearDown(container.dispose);
      container
        ..listen(_following, (previous, next) {})
        ..listen(
          exploreViewModelProvider(const ExploreArgs()),
          (previous, next) {},
        )
        ..listen(profileViewModelProvider, (previous, next) {});
    });

    test('one delete — the post leaves the feed, explore and the own-profile '
        'grid', () async {
      final created = await container
          .read(engagementActionsProvider.notifier)
          .createPost(caption: 'Fresh agbada drop', media: media);
      expect(
        _posts(await container.read(_following.future)).first.id,
        created.id,
      );

      await container
          .read(engagementActionsProvider.notifier)
          .deletePost(created.id);

      final feed = _posts(await container.read(_following.future));
      final explore = await container.read(
        exploreViewModelProvider(const ExploreArgs()).future,
      );
      await container.read(profileViewModelProvider.future);
      expect(feed.map((post) => post.id), isNot(contains(created.id)));
      expect(explore.items.map((post) => post.id), isNot(contains(created.id)));
      expect(await _lookIds(container), isNot(contains(created.id)));
      await expectLater(repository.post(created.id), throwsA(isA<Error>()));
    });

    test("someone else's post is refused and stays", () async {
      await expectLater(
        container.read(engagementActionsProvider.notifier).deletePost(postId),
        throwsA(isA<NoAccessError>()),
      );
      final feed = _posts(await container.read(_following.future));
      expect(feed.map((post) => post.id), contains(postId));
    });

    test('a failed delete leaves the post where it was', () async {
      final created = await container
          .read(engagementActionsProvider.notifier)
          .createPost(caption: 'Stays put', media: media);
      repository.failNext = Exception('server 500');

      await expectLater(
        container
            .read(engagementActionsProvider.notifier)
            .deletePost(created.id),
        throwsException,
      );

      expect(
        _posts(await container.read(_following.future)).map((p) => p.id),
        contains(created.id),
      );
      expect(container.read(deletedPostsProvider), isNot(contains(created.id)));
    });

    test('a delete hides the post for every list from the tap', () async {
      final created = await container
          .read(engagementActionsProvider.notifier)
          .createPost(caption: 'Gone at once', media: media);

      final pending = container
          .read(engagementActionsProvider.notifier)
          .deletePost(created.id);
      expect(container.read(deletedPostsProvider), contains(created.id));
      await pending;
    });
  });
}
