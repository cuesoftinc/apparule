import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Future<void> _pump(WidgetTester tester, ReelRepository repository) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(const ReelsScreen(), reelRepository: repository);
  // The track repeats, so never settle.
  await tester.pump(const Duration(milliseconds: 400));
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
    final reels = await ReelRepositoryFake().reels();
    final first = reels.first;
    await _pump(tester, ReelRepositoryFake());

    expect(find.text(first.displayName), findsWidgets);
    expect(find.text('Reels'), findsOneWidget);
    expect(find.text('Following'), findsWidgets);
    expect(find.bySemanticsLabel('Sound off'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Sound off'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Sound on'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Like').first);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.bySemanticsLabel('Unlike'), findsWidgets);
  });

  testWidgets("the ⋯ of a designer's own Reel offers Boost Reel", (
    tester,
  ) async {
    final first = (await ReelRepositoryFake().reels()).first;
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
    final first = (await ReelRepositoryFake().reels()).first;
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
    // Boost Reel is all an own Reel's ⋯ holds, so it has no ⋯ at all.
    expect(find.bySemanticsLabel('More options'), findsNothing);
    expect(find.text('Boost Reel'), findsNothing);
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
    final reels = await ReelRepositoryFake().reels();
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

  testWidgets('Loading, Error and Empty', (tester) async {
    await _pump(tester, ReelRepositoryFake(states: true));
    expect(find.byType(Skeleton), findsNWidgets(10));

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

  test('the Reel copy keeps its counts', () {
    final reel = Reel(
      id: 'r',
      designer: 'd',
      displayName: 'D',
      avatarAsset: 'a',
      caption: 'c',
      posterAsset: 'p',
      durationMs: 3000,
      likes: 1,
      comments: 0,
      reposts: 0,
      shares: 0,
      createdAt: DateTime(2026),
      saves: 2,
    ).copyWith(saved: true, saves: 3);
    expect(reel.saved, isTrue);
    expect(reel.saves, 3);
    expect(reel.likes, 1);
  });
}
