import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:flutter/material.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

/// The fake graph with 45 followers, served 20 at a time.
class _Followers extends PostRepositoryFake {
  _Followers(this.source);

  final PagedSource source;

  static final List<UserSummary> people = <UserSummary>[
    for (var i = 0; i < 45; i++)
      UserSummary(
        username: 'follower$i',
        displayName: 'Follower $i',
        isDesigner: i.isEven,
      ),
  ];

  @override
  Future<PagedPage<UserSummary>> followersPage(
    String username, {
    String? cursor,
  }) => source.serve(people, cursor);
}

void main() {
  pagedListTests(
    list: 'the followers list',
    newSource: PagedSource.new,
    rowText: (i) => 'follower$i',
    open: (tester, source) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const FollowListScreen(
          username: 'maisonadaora',
          initialKind: FollowListKind.followers,
        ),
        postRepository: _Followers(source),
        reducedMotion: true,
      );
      await settle(tester);
    },
  );

  testWidgets('a follow keeps the pages already loaded', (tester) async {
    final source = PagedSource();
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const FollowListScreen(
        username: 'maisonadaora',
        initialKind: FollowListKind.followers,
      ),
      postRepository: _Followers(source),
      reducedMotion: true,
    );
    await settle(tester);
    await scrollUntil(tester, find.text('follower25'));
    final read = List<String?>.of(source.asked);
    expect(read.length, greaterThan(1));

    // The follow fan-out invalidates the whole family: the reload reads as
    // many pages as showed, and the reader keeps their place.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(FollowListScreen)),
    );
    const args = (
      username: 'maisonadaora',
      kind: FollowListKind.followers,
    );
    final loaded = container.read(followListProvider(args)).value!.items.length;
    container.invalidate(followListProvider);
    await settle(tester);

    expect(source.asked.sublist(read.length), read);
    expect(
      container.read(followListProvider(args)).value!.items,
      hasLength(loaded),
    );
    expect(find.text('follower25'), findsOneWidget);
  });
}
