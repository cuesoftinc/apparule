import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/sample/sample_people.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/notched.dart';
import '../../../../helpers/pending_morph.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// A fake whose profile read is refused, as for an account that closed its
/// doors to the viewer.
class _Closed extends PostRepositoryFake {
  _Closed({super.now});

  @override
  Future<PublicProfile> publicProfile(String username) async =>
      throw NoAccessError('closed');
}

/// C9 designer public profile: the B6 header off the graph, the MI-7
/// morph with the unfollow confirm, the published grid.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<void> pump(WidgetTester tester, String username) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      PublicProfileScreen(username: username),
      postRepository: PostRepositoryFake(now: () => pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders the designer header: ringed avatar, graph counts, '
      'bio, the designer line, the grid', (tester) async {
    await pump(tester, 'maisonadaora');

    expect(find.text('@maisonadaora'), findsOneWidget);
    expect(find.text('Maison Adaora'), findsOneWidget);
    expect(
      find.text(
        'Bridal and eveningwear, cut and beaded by hand in Lagos. '
        'Made to measure, two fittings included.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('Lagos · Made to Measure · Ready in '),
      findsOne,
    );
    // Graph-derived counts: 3 looks · 8 followers · 2 following.
    expect(find.text('3'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(
      tester.widget<StoryRing>(find.byType(StoryRing)).kind,
      StoryRingKind.unseen,
    );
    // The published looks render beneath.
    expect(find.byType(ReelGridTile), findsNWidgets(3));
    // temi follows adaora: the quiet Following button beside Message.
    expect(find.widgetWithText(Button, 'Following'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Message'), findsOneWidget);
  });

  testWidgets('every seeded person opens a full profile with a face, bio '
      'and counts that equal their lists', (tester) async {
    final repository = PostRepositoryFake(now: () => pinned);
    for (final person in samplePeople) {
      final profile = await repository.publicProfile(person.username);
      expect(profile.avatarUrl, isNotNull, reason: person.username);
      expect(profile.bio, person.bio, reason: person.username);
      expect(
        (await repository.followersOf(person.username)).length,
        profile.followersCount,
        reason: person.username,
      );
      expect(
        (await repository.followingOf(person.username)).length,
        profile.followingCount,
        reason: person.username,
      );
      if (profile.isDesigner) {
        expect(
          (await repository.postsBy(person.username)).length,
          profile.postsCount,
          reason: person.username,
        );
      }
      await pump(tester, person.username);
      expect(find.text('@${person.username}'), findsOneWidget);
      expect(find.text(person.displayName), findsOneWidget);
      expect(find.byType(Avatar), findsWidgets, reason: person.username);
    }
  });

  testWidgets('a medium window shows the side rail, not the bottom bar', (
    tester,
  ) async {
    await pump(tester, 'maisonadaora');
    expect(find.byType(AppTabBar), findsOneWidget);

    tester.view.physicalSize = const Size(744, 1133);
    await tester.pumpAndSettle();
    expect(find.byType(AppTabBar), findsNothing);
  });

  testWidgets('MI-7: Follow morphs to Following through the graph', (
    tester,
  ) async {
    await pump(tester, 'iyabo.asooke');

    expect(find.text('Follow'), findsOneWidget);
    await tester.tap(find.text('Follow'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(Button, 'Following'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Follow'), findsNothing);
  });

  testWidgets('MI-18: the Follow morph lands while the repository is '
      'still pending — the header never skeletons (D18)', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      const PublicProfileScreen(username: 'iyabo.asooke'),
      postRepository: _GatedPostRepository(pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();

    await expectMorphsWhilePending(
      tester,
      trigger: find.text('Follow'),
      expectMorphed: () =>
          expect(find.widgetWithText(Button, 'Following'), findsOneWidget),
    );
    // The header stayed rendered through the optimistic frame.
    expect(find.text('@iyabo.asooke'), findsOneWidget);
  });

  testWidgets('unfollow is never a blind toggle — the confirm sheet '
      'gates it', (tester) async {
    await pump(tester, 'maisonadaora');

    await tester.tap(find.widgetWithText(Button, 'Following'));
    await tester.pumpAndSettle();
    expect(find.text('Unfollow?'), findsOneWidget);
    expect(
      find.text('Their new outfits will stop showing in your feed.'),
      findsOneWidget,
    );

    // Cancel leaves the graph untouched.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Button, 'Following'), findsOneWidget);

    // Confirm morphs back to the accent Follow.
    await tester.tap(find.widgetWithText(Button, 'Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unfollow @maisonadaora'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(Button, 'Follow'), findsOneWidget);
  });

  testWidgets('a shopper has nothing to follow: Message stands alone and the '
      'Looks tab says so', (tester) async {
    await pump(tester, 'hessa.almarri');

    expect(find.text('Hessa Al Marri'), findsOneWidget);
    expect(find.textContaining('Measurements are private'), findsNothing);
    expect(find.widgetWithText(Button, 'Follow'), findsNothing);
    expect(find.widgetWithText(Button, 'Message'), findsOneWidget);
    expect(find.byType(ReelGridTile), findsNothing);
    expect(find.text('No looks yet'), findsOneWidget);
  });

  testWidgets('the Tagged tab of another account speaks of them', (
    tester,
  ) async {
    await pump(tester, 'maisonadaora');
    await tester.tap(find.bySemanticsLabel('Tagged'));
    await tester.pumpAndSettle();

    expect(find.text('No tagged looks yet'), findsOneWidget);
    expect(find.text('Looks that tag them show up here.'), findsOneWidget);
  });

  testWidgets('a profile the engine refuses is the No Access page, not an '
      'error', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      const PublicProfileScreen(username: 'maisonadaora'),
      postRepository: _Closed(now: () => pinned),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NotFoundState), findsOneWidget);
    expect(find.text('This profile is not available'), findsOneWidget);
    expect(find.byType(AppLoadFailed), findsNothing);
  });

  testWidgets('an unknown username renders the not-found state', (
    tester,
  ) async {
    await pump(tester, 'nobody.here');

    expect(find.byType(NotFoundState), findsOneWidget);
    expect(find.text('This profile is not available'), findsOneWidget);
    expect(
      find.text('It may have been removed or made private.'),
      findsOneWidget,
    );
    expect(find.text('Back'), findsWidgets);
    expect(find.byType(AppLoadFailed), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(find.textContaining('Exception'), findsNothing);
    expect(find.textContaining('StateError'), findsNothing);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester, 'maisonadaora');
    await expectContentClearOfTopInsets(tester);
  });

  group('Public profile in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          reducedMotion: true,
          const PublicProfileScreen(username: 'iyabo.asooke'),
          variant,
          postRepository: PostRepositoryFake(now: () => pinned),
          overrides: <Override>[
            clockProvider.overrideWith(
              (ref) =>
                  () => pinned,
            ),
          ],
        );

        expect(find.widgetWithText(Button, 'Follow'), findsOneWidget);
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;
        final handle = tester.widget<Text>(find.text('@iyabo.asooke'));
        expect(handle.style?.color, colors.textPrimary);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

/// The CLASS 2 gate: `setFollow` blocks on a completer the test never
/// completes — optimism must land without the round-trip.
class _GatedPostRepository extends PostRepositoryFake {
  _GatedPostRepository(DateTime pinned) : super(now: () => pinned);

  final Completer<void> _gate = Completer<void>();

  @override
  Future<void> setFollow(String username, {required bool follow}) =>
      _gate.future;
}
