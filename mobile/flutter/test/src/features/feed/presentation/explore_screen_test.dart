import 'dart:async';

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';

/// The first read fails and the second waits until [release] completes.
class _WaitAfterFailPosts extends PostRepositoryFake {
  final Completer<void> release = Completer<void>();
  int _calls = 0;

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
  }) async {
    if (_calls++ == 0) throw StateError('Explore unavailable');
    await release.future;
    return super.explore(
      query: query,
      tag: tag,
      category: category,
      nearMe: nearMe,
    );
  }
}

/// Records what each explore read asked for.
class _RecordingPosts extends PostRepositoryFake {
  final List<({String query, String? category})> reads =
      <({String query, String? category})>[];

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
  }) {
    reads.add((query: query, category: category));
    return super.explore(
      query: query,
      tag: tag,
      category: category,
      nearMe: nearMe,
    );
  }
}

/// C3 over the seeded fake: browse grid, sectioned search results with
/// the MI-7 follow morph, per-section empties. 390px canvas width.
void main() {
  Future<void> bootToExplore(
    WidgetTester tester, {
    String region = 'NG',
    PostRepositoryFake? posts,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: posts,
      overrides: [deviceRegionProvider.overrideWithValue(region)],
    );
    routerOf(tester).go(const ExploreRoute().location);
    await tester.pumpAndSettle();
  }

  testWidgets('a replay tile opens the replay, not a missing post', (
    tester,
  ) async {
    await bootToExplore(tester);
    final tile = find.ancestor(
      of: find.textContaining('Suit Fitting Replay'),
      matching: find.byType(LiveTile),
    );
    await tester.ensureVisible(tile.first);
    await tester.pumpAndSettle();
    await tester.tap(tile.first);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();

    expect(find.byType(LiveViewerScreen), findsOneWidget);
    expect(find.byType(PostDetailScreen), findsNothing);
  });

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
  }

  testWidgets('a category chip asks the server for it, a search asks for '
      'none (R120)', (tester) async {
    final posts = _RecordingPosts();
    await bootToExplore(tester, posts: posts);
    expect(posts.reads.last.category, isNull);

    await tester.tap(find.text('Men'));
    await tester.pumpAndSettle();
    expect(posts.reads.last.category, 'men');

    await tester.dragUntilVisible(
      find.text('Aso Oke'),
      find.byType(ListView).first,
      const Offset(-120, 0),
    );
    await tester.tap(find.text('Aso Oke'));
    await tester.pumpAndSettle();
    expect(posts.reads.last.category, 'aso_oke');

    await tester.dragUntilVisible(
      find.text('All'),
      find.byType(ListView).first,
      const Offset(120, 0),
    );
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(posts.reads.last.category, isNull);

    await tester.tap(find.text('Women'));
    await tester.pumpAndSettle();
    expect(posts.reads.last.category, 'women');

    await search(tester, 'ankara');
    expect(posts.reads.last, (query: 'ankara', category: null));
  });

  testWidgets('browse renders the seeded 3-col grid with the filter '
      'chips', (tester) async {
    await bootToExplore(tester);

    expect(
      find.bySemanticsLabel(
        'Natural-coloured linen kaftan with hand-stitched trim at the neck and '
        'cuffs, over loose trousers, a bright Abuja studio with plants and a '
        'plain white wall',
      ),
      findsOneWidget,
    );
    expect(find.text('Fits You'), findsOneWidget);
    expect(find.text('Women'), findsOneWidget);
  });

  testWidgets('the filter control opens the sheet and Show Results narrows '
      'the grid', (tester) async {
    await bootToExplore(tester);
    final tiles = find.byType(ReelGridTile);
    final all = tiles.evaluate().length;

    await tester.tap(find.bySemanticsLabel('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget);
    for (final label in <String>[
      'Category',
      'Price',
      'City',
      'Sort By',
      'Show Results',
      'Reset',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Under ₦25,000'), findsOneWidget);

    await tester.tap(find.text('Ankara').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show Results'));
    await tester.pumpAndSettle();

    expect(find.text('Filters'), findsNothing);
    expect(tiles.evaluate().length, lessThan(all));
  });

  testWidgets("the price row starts on the viewer's own currency, with "
      "bands at the API's rates", (tester) async {
    await bootToExplore(tester, region: 'GB');
    await tester.tap(find.bySemanticsLabel('Filter'));
    await tester.pumpAndSettle();
    expect(find.text('Under ₦25,000'), findsNothing);
    expect(find.text('Under £15'), findsOneWidget);
    final pound = tester.widget<AppChip>(find.widgetWithText(AppChip, '£'));
    expect(pound.selected, isTrue);

    await tester.tap(find.widgetWithText(AppChip, '₦'));
    await tester.pumpAndSettle();
    expect(find.text('Under ₦25,000'), findsOneWidget);
  });

  testWidgets('Try Again shows Loading, not the old error, while the read '
      'waits', (tester) async {
    final posts = _WaitAfterFailPosts();
    await tester.pumpApp(
      reducedMotion: true,
      const ExploreScreen(),
      postRepository: posts,
    );
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t load Discover'), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Couldn’t load Discover'), findsNothing);
    expect(find.byType(StateMessage), findsNothing);

    posts.release.complete();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Couldn’t load Discover'), findsNothing);
    // The Looks heading sits below the Runways, Events and Fashion Weeks rows.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('Looks for You'), findsOneWidget);
  });

  testWidgets('a grid tile opens C4', (tester) async {
    await bootToExplore(tester);

    await tester.tap(
      find.bySemanticsLabel(
        'Natural-coloured linen kaftan with hand-stitched trim at the neck and '
        'cuffs, over loose trousers, a bright Abuja studio with plants and a '
        'plain white wall',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(PostDetailScreen), findsOneWidget);
  });

  testWidgets('search sections designers above outfits, with the MI-7 '
      'follow morph mutating the graph', (tester) async {
    await bootToExplore(tester);
    await search(tester, 'adaora');

    expect(find.widgetWithText(AppSectionHead, 'Designers'), findsOneWidget);
    expect(find.text('Maison Adaora'), findsOneWidget);
    // temi already follows adaora — the morph starts at Following.
    expect(find.text('Following'), findsOneWidget);

    // MI-7: unfollow is never a blind toggle — the confirm sheet arms it.
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unfollow @maisonadaora'));
    await tester.pumpAndSettle();
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('a designer search row opens the C9 profile', (tester) async {
    await bootToExplore(tester);
    await search(tester, 'bridal');

    // The row body is the profile affordance (live-QA sweep: the
    // bespoke row it replaced navigated nowhere).
    await tester.tap(find.text('Maison Adaora'));
    await tester.pumpAndSettle();

    final profile = tester.widget<PublicProfileScreen>(
      find.byType(PublicProfileScreen),
    );
    expect(profile.username, 'maisonadaora');
  });

  testWidgets('a no-match query renders the search empty state', (
    tester,
  ) async {
    await bootToExplore(tester);
    await search(tester, 'zzzz');

    expect(find.byType(StateMessage), findsOneWidget);
    expect(find.text('No results found'), findsOneWidget);
    expect(
      find.text('Try a different word, or clear a filter.'),
      findsOneWidget,
    );
    expect(find.text('Clear Filters'), findsOneWidget);
  });

  testWidgets('long-press peeks a grid tile: scale 0.97 + dim (D24)', (
    tester,
  ) async {
    await bootToExplore(tester);

    final tile = find.bySemanticsLabel(
      'Ivory crepe mermaid wedding gown with a hand-beaded illusion back and '
      'a short chapel train, the marble entrance of a Lagos hotel ballroom '
      'with tall windows',
    );
    final gesture = await tester.startGesture(tester.getCenter(tile));
    // Past the long-press timeout — the peek engages.
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));

    final scale = tester.widget<AnimatedScale>(
      find.ancestor(of: tile, matching: find.byType(AnimatedScale)).first,
    );
    expect(scale.scale, 0.97);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedScale>(
            find.ancestor(of: tile, matching: find.byType(AnimatedScale)).first,
          )
          .scale,
      1,
    );
  });

  testWidgets('submitted queries persist into the recent-searches '
      'dropdown; the in-field × clears (D36)', (tester) async {
    await bootToExplore(tester);
    await search(tester, 'bridal');

    // The in-field clear replaces the empty-state-only escape.
    await tester.tap(find.bySemanticsLabel('Clear Search'));
    await tester.pumpAndSettle();
    expect(find.text('Designers'), findsNothing);

    // Focus with an empty field → the dropdown lists the recent term
    // (the field itself is empty, so the text can only be the row).
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.text('bridal'), findsOneWidget);

    // Tapping it re-submits the search.
    await tester.tap(find.text('bridal'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppSectionHead, 'Designers'), findsOneWidget);
    expect(find.text('Maison Adaora'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToExplore(tester);
    await expectContentClearOfTopInsets(tester);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      testWidgets('draws Discover in ${mode.name} on ${platform.name} '
          'without overflow', (tester) async {
        tester.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpApp(
          reducedMotion: true,
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).copyWith(platform: platform),
              child: const ExploreScreen(),
            ),
          ),
          themeMode: mode,
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppChip), findsAtLeastNWidgets(4));
        expect(find.text('Fits You'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
