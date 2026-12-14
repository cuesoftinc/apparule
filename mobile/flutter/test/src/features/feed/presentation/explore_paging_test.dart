import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/paged_fakes.dart';

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(ExploreScreen)));

Future<void> _boot(
  WidgetTester tester, {
  required PagedPosts posts,
  PagedReels? reels,
}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    postRepository: posts,
    reelRepository: reels,
  );
  routerOf(tester).go(const ExploreRoute().location);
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

void main() {
  const browse = ExploreArgs();

  testWidgets('the grid opens on a first page and reads the next ones near '
      'the end, without a repeat', (tester) async {
    final posts = PagedPosts();
    await _boot(tester, posts: posts);
    expect(posts.explore.asked.first, isNull);
    expect(
      _container(tester).read(exploreViewModelProvider(browse)).value?.items,
      isNotEmpty,
    );

    await _scrollDown(tester);

    expect(posts.explore.asked, <String?>[null, '20', '40']);
    final state = _container(
      tester,
    ).read(exploreViewModelProvider(browse)).requireValue;
    expect(state.items, hasLength(45));
    expect(state.items.map((p) => p.id).toSet(), hasLength(45));
    expect(state.hasMore, isFalse);
  });

  testWidgets('a failed next page shows Try Again, and the retry reads it', (
    tester,
  ) async {
    final posts = PagedPosts();
    posts.explore.failOnce = '20';
    await _boot(tester, posts: posts);
    await _scrollDown(tester, times: 3);

    expect(find.text('Try Again'), findsOneWidget);
    final failed = _container(
      tester,
    ).read(exploreViewModelProvider(browse)).requireValue;
    expect(failed.loadMoreError, isNotNull);
    expect(failed.items, hasLength(20), reason: 'nothing loaded is lost');

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    await _scrollDown(tester);

    expect(posts.explore.asked, <String?>[null, '20', '20', '40']);
    expect(find.text('Try Again'), findsNothing);
    expect(
      _container(
        tester,
      ).read(exploreViewModelProvider(browse)).requireValue.items,
      hasLength(45),
    );
  });

  testWidgets('pull to refresh reads the first page again and keeps the list '
      'free of repeats', (tester) async {
    final posts = PagedPosts();
    await _boot(tester, posts: posts);
    await _scrollDown(tester);
    await tester.drag(
      find.byType(AppRefreshScrollView),
      const Offset(0, 9000),
    );
    await tester.pumpAndSettle();
    final before = posts.explore.asked.where((c) => c == null).length;

    await tester.fling(
      find.byType(AppRefreshScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(posts.explore.asked.where((c) => c == null).length, before + 1);
    final state = _container(
      tester,
    ).read(exploreViewModelProvider(browse)).requireValue;
    expect(state.items.map((p) => p.id).toSet(), hasLength(state.items.length));
  });

  testWidgets('a search pages its designers and its Reels', (tester) async {
    final posts = PagedPosts();
    final reels = PagedReels();
    await _boot(tester, posts: posts, reels: reels);
    final needle = (await reels.reelsPage()).items.first.designer;
    reels.forYou.asked.clear();

    await tester.enterText(find.byType(TextField), needle);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(posts.designers.asked, <String?>[null]);

    await tester.tap(find.widgetWithText(AppChip, 'Designers'));
    await tester.pumpAndSettle();
    await _scrollDown(tester);
    expect(posts.designers.asked, <String?>[null, '20', '40']);
    final designers = _container(
      tester,
    ).read(exploreDesignersProvider(needle)).requireValue;
    expect(designers.items, hasLength(45));
    expect(designers.items.map((d) => d.username).toSet(), hasLength(45));

    // The bar left with the scroll and the chip row runs past the edge.
    await tester.drag(find.byType(AppRefreshScrollView), const Offset(0, 9000));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(AppChip, 'Reels'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(AppChip, 'Reels'));
    await tester.pumpAndSettle();
    expect(reels.forYou.asked.first, isNull);
    await _scrollDown(tester);
    expect(reels.forYou.asked, <String?>[null, '20', '40']);
    final found = _container(
      tester,
    ).read(discoverReelsProvider(needle)).requireValue;
    expect(found.items, hasLength(45));
    expect(found.items.map((r) => r.id).toSet(), hasLength(45));
  });
}
