import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';

/// FollowGraphController two-surface contract (CLASS 1 + CLASS 2 locks):
/// the overlay flips SYNCHRONOUSLY (optimistic-by-construction), one
/// mutation re-derives EVERY declared surface — C12 lists, C9 headers,
/// C3 sections, C10's viewer set, and the Home list and story tray (D02) —
/// and a failed
/// reconcile rolls the overlay back and rethrows.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const designer = 'iyabo.asooke';

  late ProviderContainer container;
  late PostRepositoryFake repository;
  late int homeRebuilds;
  late int trayRebuilds;

  /// The designers of every post the live Home Following list shows, every
  /// page loaded.
  Future<Set<String>> homeDesigners() async {
    final home = homeFeedListProvider(FeedTab.following);
    var pages = await container.read(home.future);
    while (pages.hasMore) {
      await container.read(home.notifier).loadMore();
      pages = container.read(home).requireValue;
    }
    return <String>{
      for (final item in pages.items)
        if (item is FeedPostItem) item.post.designer.username,
    };
  }

  setUp(() async {
    repository = PostRepositoryFake(now: () => DateTime.utc(2026, 7, 22, 12));
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: repository,
      ),
    );
    addTearDown(container.dispose);

    // Keep-alive listeners on every declared fan-out surface.
    homeRebuilds = 0;
    trayRebuilds = 0;
    container
      ..listen(homeFeedListProvider(FeedTab.following), (previous, next) {
        if (next.hasValue) homeRebuilds++;
      })
      ..listen(homeStoryTrayProvider, (previous, next) {
        if (next.hasValue) trayRebuilds++;
      })
      ..listen(
        followListProvider((
          username: designer,
          kind: FollowListKind.followers,
        )),
        (previous, next) {},
      )
      ..listen(publicProfileViewModelProvider(designer), (previous, next) {})
      ..listen(profileViewModelProvider, (previous, next) {})
      ..listen(exploreViewModelProvider(query: designer), (previous, next) {})
      ..listen(viewerFollowingSetProvider, (previous, next) {});

    await container.read(homeFeedListProvider(FeedTab.following).future);
    await container.read(homeStoryTrayProvider.future);
    await container.read(
      followListProvider((
        username: designer,
        kind: FollowListKind.followers,
      )).future,
    );
    await container.read(publicProfileViewModelProvider(designer).future);
    await container.read(profileViewModelProvider.future);
    await container.read(exploreViewModelProvider(query: designer).future);
    await container.read(viewerFollowingSetProvider.future);
    homeRebuilds = 0;
    trayRebuilds = 0;
  });

  test('the overlay flips synchronously — the morph never waits for the '
      'round-trip (MI-18)', () async {
    final controller = container.read(followGraphControllerProvider.notifier);

    final pending = controller.setFollow(designer, follow: true);
    // BEFORE the repository answers: the local graph already says
    // following.
    expect(container.read(followGraphControllerProvider)[designer], isTrue);
    await pending;
  });

  test('one follow re-derives every declared surface', () async {
    await container
        .read(followGraphControllerProvider.notifier)
        .setFollow(designer, follow: true);

    // D02: the mounted Home branch re-derives — the list and the rings.
    await container.read(homeFeedListProvider(FeedTab.following).future);
    await container.read(homeStoryTrayProvider.future);
    expect(homeRebuilds, greaterThanOrEqualTo(1));
    expect(trayRebuilds, greaterThanOrEqualTo(1));
    // iyabo's posts join the live Home list.
    expect(await homeDesigners(), contains(designer));

    // C12: the designer's followers list gains the viewer.
    final followers = await container.read(
      followListProvider((
        username: designer,
        kind: FollowListKind.followers,
      )).future,
    );
    expect(
      followers.items.map((user) => user.username),
      contains('temi.adeyemi'),
    );

    // C9 public header morph + count.
    final publicProfile = await container.read(
      publicProfileViewModelProvider(designer).future,
    );
    expect(publicProfile.profile.viewerFollows, isTrue);

    // C9 own following count.
    final ownProfile = await container.read(profileViewModelProvider.future);
    expect(ownProfile?.followingCount, 3); // 2 seeded + iyabo

    // C3 sections.
    final explore = await container.read(
      exploreViewModelProvider(query: designer).future,
    );
    expect(explore.designers.single.viewerFollows, isTrue);

    // C10 rows.
    final following = await container.read(viewerFollowingSetProvider.future);
    expect(following, contains(designer));
  });

  test('a failed reconcile rolls the overlay back and rethrows (the '
      'caller toasts via runAction)', () async {
    repository.failNext = Exception('server 500');
    final controller = container.read(followGraphControllerProvider.notifier);

    await expectLater(
      controller.setFollow(designer, follow: true),
      throwsException,
    );

    // Overlay reverted…
    expect(
      container.read(followGraphControllerProvider).containsKey(designer),
      isFalse,
    );
    // …and the repository never mutated.
    expect(await homeDesigners(), isNot(contains(designer)));
  });
}
