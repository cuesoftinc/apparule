import 'dart:async' show Completer;

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/reel_player_skeleton.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart'
    show viewerFollowingSetProvider;
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_app.dart';

Future<void> _pump(
  WidgetTester tester,
  ReelRepository repository, {
  List<Override> overrides = const <Override>[],
  String? initialReelId,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    ReelsScreen(
      initialReelId: initialReelId,
      standalone: initialReelId != null,
    ),
    reelRepository: repository,
    overrides: overrides,
  );
  // The track repeats, so never settle.
  await tester.pump(const Duration(milliseconds: 400));
}

/// The sample Reels with a feed that answers [page]: empty, or failing.
class _FeedOf extends ReelRepositoryFake {
  _FeedOf(this.page);

  final Future<PagedPage<Reel>> Function() page;

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) => page();
}

/// The `/me` account [username]: a designer, aged 18 and over unless
/// [adult] is false.
SignedInViewer _designer(String username, {bool adult = true}) =>
    SignedInViewer(
      id: 'acct-$username',
      username: username,
      displayName: username,
      isDesigner: true,
      isAdult: adult,
    );

void main() {
  testWidgets('draws the first Reel, toggles sound and likes', (tester) async {
    final reels = (await ReelRepositoryFake().reelsPage()).items;
    final first = reels.first;
    await _pump(tester, ReelRepositoryFake());

    expect(find.text(first.displayName), findsWidgets);
    expect(find.text('Reels'), findsOneWidget);
    expect(find.text('Following'), findsWidgets);
    expect(
      find.bySemanticsLabel('Sound on'),
      findsOneWidget,
      reason: 'the Reels tab plays with sound, as Instagram does',
    );

    await tester.tap(find.bySemanticsLabel('Sound on'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Sound off'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Like').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Unlike'), findsWidgets);
  });

  testWidgets("the ⋯ of a designer's own Reel offers Boost Reel", (
    tester,
  ) async {
    final first = (await ReelRepositoryFake().reelsPage()).items.first;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: ReelRepositoryFake(),
      adsRepository: AdsRepositoryFake(viewer: first.designer),
      signedInViewer: _designer(first.designer),
    );
    // The Reels load, then who is signed in: no ⋯ is drawn before that.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('More options').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Boost Reel'), findsOneWidget);
    await tester.tap(find.text('Boost Reel'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Boost Post'), findsOneWidget);
  });

  // ads.go adsEligible refuses every advertiser route below 18_plus.
  testWidgets('a designer under 18 gets no Boost Reel on their own Reel', (
    tester,
  ) async {
    final first = (await ReelRepositoryFake().reelsPage()).items.first;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: ReelRepositoryFake(),
      adsRepository: AdsRepositoryFake(viewer: first.designer),
      signedInViewer: _designer(first.designer, adult: false),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('More options').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Boost Reel'), findsNothing);
    expect(find.text('Delete Reel'), findsOneWidget);
  });

  testWidgets('any own Reel offers Share and Delete Reel; Delete asks first, '
      'then the Reel leaves the player', (tester) async {
    final first = (await ReelRepositoryFake().reelsPage()).items.first;
    final repository = ReelRepositoryFake(viewer: first.designer);
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: repository,
      // Not an advertiser: no Boost Reel, yet the Reel can still go.
      signedInViewer: _designer(first.designer, adult: false),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    Future<void> settle() async {
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.tap(find.bySemanticsLabel('More options').first);
    await settle();
    expect(find.text('Share'), findsWidgets);
    await tester.tap(find.text('Delete Reel'));
    await settle();
    expect(find.text('Delete Reel?'), findsOneWidget);
    await tester.tap(find.text('Delete Reel').last);
    await settle();
    expect(find.text('Reel deleted'), findsOneWidget);
    final left = (await repository.reelsPage()).items.map((r) => r.id);
    expect(left, isNot(contains(first.id)));
    expect(find.text(first.caption), findsNothing);
    // The toast's timer runs out before the tree goes.
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('reposting shows the Reposted toast under the header', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 54);
    tester.view.viewPadding = const FakeViewPadding(top: 54);
    await _pump(tester, ReelRepositoryFake());

    await tester.tap(find.bySemanticsLabel('Repost').first);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    final toast = find.text('Reposted to your profile');
    expect(toast, findsOneWidget);
    // Figma: x 16, y 106 (54 status bar, 44 header, 8 gap), 361 x 52.
    final rect = tester.getRect(
      find.ancestor(of: toast, matching: find.byType(SizedBox)).first,
    );
    expect(rect.top, 106);
    expect(rect.left, 16);
    expect(rect.size, const Size(361, 52));

    await tester.pump(const Duration(seconds: 4));
    expect(toast, findsNothing);
  });

  testWidgets('a swipe up snaps to the next Reel', (tester) async {
    final reels = (await ReelRepositoryFake().reelsPage()).items;
    await _pump(tester, ReelRepositoryFake());

    await tester.fling(find.byType(PageView), const Offset(0, -600), 1500);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text(reels[1].displayName), findsWidgets);
  });

  testWidgets('comment opens the comments sheet', (tester) async {
    await _pump(tester, ReelRepositoryFake());
    await tester.tap(find.bySemanticsLabel('Comment').first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Comments'), findsOneWidget);
    // The Figma title is centred on the sheet, 393 wide.
    expect(tester.getCenter(find.text('Comments')).dx, closeTo(196.5, 0.5));
  });

  /// The viewer follows [following].
  Override follows(Set<String> following) =>
      viewerFollowingSetProvider.overrideWith((ref) async => following);

  Future<void> openFollowingEmpty(WidgetTester tester) async {
    await tester.tap(find.text('Following').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('an empty Following says the people followed have not posted '
      '(N224)', (tester) async {
    await _pump(
      tester,
      ReelRepositoryFake(states: true),
      overrides: <Override>[
        follows(<String>{'kemi.asoebi'}),
      ],
    );
    await openFollowingEmpty(tester);
    expect(
      find.text('People you follow haven’t posted Reels yet'),
      findsOneWidget,
    );
    expect(find.text('Follow designers to see their Reels'), findsNothing);
  });

  testWidgets('Loading, Error and Empty', (tester) async {
    await _pump(
      tester,
      ReelRepositoryFake(states: true),
      overrides: <Override>[follows(const <String>{})],
    );
    // The loading Reel is the player skeleton: 20 bones where the loaded
    // player lands the sound toggle, rail, author row, caption, audio, track.
    expect(find.byType(ReelPlayerSkeleton), findsOneWidget);
    expect(find.byType(Skeleton), findsNWidgets(20));

    // The failed read lands one frame after the tab switch builds it.
    await tester.tap(find.text('Following').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Couldn’t load Reels'), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Follow designers to see their Reels'), findsOneWidget);
    expect(find.text('Find Designers'), findsOneWidget);
  });

  // A shared link or a tapped tile names a Reel: it plays first whatever the
  // feed answers (the web showed "No Reels yet" over a shared Reel).
  for (final (name, page) in <(String, Future<PagedPage<Reel>> Function())>[
    ('empty', () async => const PagedPage<Reel>(<Reel>[])),
    ('failing', () async => throw StateError('Reels unavailable')),
    ('still loading', () => Completer<PagedPage<Reel>>().future),
  ]) {
    testWidgets('the named Reel leads over an $name feed', (tester) async {
      final named = (await ReelRepositoryFake().reelsPage()).items.last;
      await _pump(
        tester,
        _FeedOf(page),
        overrides: <Override>[follows(const <String>{})],
        initialReelId: named.id,
      );

      expect(find.text(named.displayName), findsWidgets);
      expect(find.text('Couldn’t load Reels'), findsNothing);
      expect(find.text('Follow designers to see their Reels'), findsNothing);
      expect(find.byType(ReelPlayerSkeleton), findsNothing);
    });
  }

  testWidgets('a linked Reel that does not exist is Not Found, not No Reels', (
    tester,
  ) async {
    await _pump(
      tester,
      ReelRepositoryFake(),
      initialReelId: 'no-such-reel',
    );

    expect(find.text('This post isn’t available'), findsOneWidget);
    expect(find.text('Back to Home'), findsOneWidget);
    expect(find.text('No Reels yet'), findsNothing);
  });
}
