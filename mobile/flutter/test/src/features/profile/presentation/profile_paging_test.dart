import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/paged_fakes.dart';
import '../../../../helpers/pump_app.dart';

const SignedInViewer _designer = SignedInViewer(
  id: 'acct-temi',
  username: 'temi.adeyemi',
  displayName: 'Temitope Adeyemi',
  isDesigner: true,
  isAdult: true,
);

Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  required PagedPosts posts,
  PagedReels? reels,
  SignedInViewer? viewer,
}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    reducedMotion: true,
    screen,
    postRepository: posts,
    reelRepository: reels,
    signedInViewer: viewer,
  );
  await tester.pumpAndSettle();
}

/// Scrolls the page up by [times] long strokes, letting each page land.
Future<void> _scrollDown(WidgetTester tester, {int times = 8}) async {
  for (var i = 0; i < times; i++) {
    await tester.drag(
      find.byType(AppRefreshScrollView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
  }
}

/// The tab of the profile's own strip (the bottom bar has a Reels too).
Finder _tab(String label) => find.descendant(
  of: find.byType(ProfileTabs),
  matching: find.bySemanticsLabel(label),
);

Future<void> _top(WidgetTester tester) async {
  await tester.drag(find.byType(AppRefreshScrollView), const Offset(0, 9000));
  await tester.pumpAndSettle();
}

Future<void> _pull(WidgetTester tester) async {
  await tester.fling(
    find.byType(AppRefreshScrollView),
    const Offset(0, 400),
    1000,
  );
  await tester.pumpAndSettle();
}

PagedGrid _grid(
  WidgetTester tester,
  Type screen,
  String user,
  ProfileTab tab,
) => ProviderScope.containerOf(
  tester.element(find.byType(screen)),
).read(profileTilesProvider((username: user, tab: tab))).requireValue;

typedef PagedGrid = PagedState<ProfileTileData>;

void main() {
  const user = 'maisonadaora';

  Future<void> expectWalk(
    WidgetTester tester,
    Type screen,
    String name,
    ProfileTab tab,
    PageScript script,
  ) async {
    expect(script.asked.first, isNull);
    await _scrollDown(tester);
    expect(script.asked, <String?>[null, '20', '40']);
    final grid = _grid(tester, screen, name, tab);
    expect(grid.items, hasLength(45));
    expect(grid.items.map((t) => t.id).toSet(), hasLength(45));
    expect(grid.hasMore, isFalse);
  }

  group('another profile', () {
    testWidgets('the Looks grid opens on a first page and reads the next '
        'ones near the end, without a repeat', (tester) async {
      final posts = PagedPosts();
      await _pump(
        tester,
        const PublicProfileScreen(username: user),
        posts: posts,
      );
      await expectWalk(
        tester,
        PublicProfileScreen,
        user,
        ProfileTab.looks,
        posts.looks,
      );
    });

    testWidgets('a failed next page shows Try Again and the retry reads it', (
      tester,
    ) async {
      final posts = PagedPosts();
      posts.looks.failOnce = '20';
      await _pump(
        tester,
        const PublicProfileScreen(username: user),
        posts: posts,
      );
      await _scrollDown(tester, times: 3);

      expect(find.text('Try Again'), findsOneWidget);
      expect(
        _grid(tester, PublicProfileScreen, user, ProfileTab.looks).items,
        hasLength(20),
      );

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      expect(posts.looks.asked, <String?>[null, '20', '20', '40']);
      expect(find.text('Try Again'), findsNothing);
      expect(
        _grid(tester, PublicProfileScreen, user, ProfileTab.looks).items,
        hasLength(45),
      );
    });

    testWidgets('pull to refresh reads the header and the first page again', (
      tester,
    ) async {
      final posts = PagedPosts();
      await _pump(
        tester,
        const PublicProfileScreen(username: user),
        posts: posts,
      );
      await _scrollDown(tester);
      await _top(tester);
      final firsts = posts.looks.asked.where((c) => c == null).length;
      final headers = posts.profileReads;

      await _pull(tester);

      expect(posts.looks.asked.where((c) => c == null).length, firsts + 1);
      expect(posts.profileReads, headers + 1);
      final grid = _grid(tester, PublicProfileScreen, user, ProfileTab.looks);
      expect(grid.items.map((t) => t.id).toSet(), hasLength(grid.items.length));
    });

    testWidgets('the Reels, Reposts and Tagged grids page on their own', (
      tester,
    ) async {
      final posts = PagedPosts();
      final reels = PagedReels();
      await _pump(
        tester,
        const PublicProfileScreen(username: user),
        posts: posts,
        reels: reels,
      );

      await tester.tap(_tab('Reels'));
      await tester.pumpAndSettle();
      await expectWalk(
        tester,
        PublicProfileScreen,
        user,
        ProfileTab.reels,
        reels.profile,
      );

      await _top(tester);
      await tester.tap(_tab('Reposts'));
      await tester.pumpAndSettle();
      await expectWalk(
        tester,
        PublicProfileScreen,
        user,
        ProfileTab.reposts,
        posts.reposts,
      );

      await _top(tester);
      await tester.tap(_tab('Tagged'));
      await tester.pumpAndSettle();
      await expectWalk(
        tester,
        PublicProfileScreen,
        user,
        ProfileTab.tagged,
        posts.tagged,
      );
    });

    testWidgets('a tab pulls to refresh on its own page one', (tester) async {
      final posts = PagedPosts();
      await _pump(
        tester,
        const PublicProfileScreen(username: user),
        posts: posts,
      );
      await tester.tap(_tab('Reposts'));
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      await _top(tester);
      final firsts = posts.reposts.asked.where((c) => c == null).length;

      await _pull(tester);

      expect(posts.reposts.asked.where((c) => c == null).length, firsts + 1);
    });
  });

  group('the own profile', () {
    testWidgets("a shopper's Looks grid lists their own looks, not the saved "
        'ones', (tester) async {
      final posts = PagedPosts();
      await _pump(tester, const ProfileScreen(), posts: posts);
      await expectWalk(
        tester,
        ProfileScreen,
        'temi.adeyemi',
        ProfileTab.looks,
        posts.looks,
      );
      expect(posts.saved.asked, isEmpty);
    });

    testWidgets('the Saved shortcut opens the saved looks and pages them', (
      tester,
    ) async {
      final posts = PagedPosts();
      await _pump(tester, const ProfileScreen(), posts: posts);
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await _scrollDown(tester, times: 3);
      expect(posts.saved.asked.first, isNull);
      expect(posts.saved.asked.length, greaterThan(1));
    });

    testWidgets("a designer's Looks grid pages the published looks and pulls "
        'to refresh with the header', (tester) async {
      final posts = PagedPosts();
      await _pump(
        tester,
        const ProfileScreen(),
        posts: posts,
        viewer: _designer,
      );
      await expectWalk(
        tester,
        ProfileScreen,
        'temi.adeyemi',
        ProfileTab.looks,
        posts.looks,
      );
      expect(posts.saved.asked, isEmpty);

      await _top(tester);
      final firsts = posts.looks.asked.where((c) => c == null).length;
      final headers = posts.profileReads;
      await _pull(tester);
      expect(posts.looks.asked.where((c) => c == null).length, firsts + 1);
      expect(posts.profileReads, headers + 1);
    });

    testWidgets('a failed next page of the saved looks shows Try Again', (
      tester,
    ) async {
      final posts = PagedPosts();
      posts.saved.failOnce = '20';
      await _pump(tester, const ProfileScreen(), posts: posts);
      await tester.tap(find.text('Saved'));
      await tester.pumpAndSettle();
      await _scrollDown(tester, times: 3);
      expect(find.text('Try Again'), findsOneWidget);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      await _scrollDown(tester);
      expect(posts.saved.asked, <String?>[null, '20', '20', '40']);
    });
  });
}
