import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

/// The sample Reels, each with a ready HLS manifest as the API sends it.
class _VideoReels extends ReelRepositoryFake {
  @override
  Future<List<Reel>> reels({bool following = false}) async => <Reel>[
    for (final r in await super.reels(following: following))
      r.copyWith(videoAsset: 'http://media.test/${r.id}/master.m3u8'),
  ];
}

Future<List<Reel>> _reels() => _VideoReels().reels();

Future<void> _pump(
  WidgetTester tester,
  FakeReelVideos videos, {
  bool reducedMotion = false,
  bool withVideo = true,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const ReelsScreen(),
    reelRepository: withVideo ? _VideoReels() : ReelRepositoryFake(),
    overrides: [videos.override],
    reducedMotion: reducedMotion,
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 50)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('the Reel on screen plays muted and the next one is ready', (
    tester,
  ) async {
    final reels = await _reels();
    final videos = FakeReelVideos();
    await _pump(tester, videos);

    expect(videos.playing, hasLength(1));
    final now = videos.playing.single;
    expect(now.url.path, contains(reels[0].id));
    expect(now.volume, 0);
    expect(now.looping, isTrue);
    final next = videos.of(reels[1].id).single;
    expect(next.playing, isFalse, reason: 'the next Reel waits, paused');
    expect(next.disposed, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a swipe plays the next Reel and releases the last', (
    tester,
  ) async {
    final reels = await _reels();
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    final first = videos.of(reels[0].id).single;
    final second = videos.of(reels[1].id).single;

    await tester.fling(find.byType(PageView), const Offset(0, -600), 1500);
    await _pumpFor(tester, const Duration(milliseconds: 800));

    expect(second.playing, isTrue);
    expect(
      videos.of(reels[1].id),
      hasLength(1),
      reason: 'the warm one is used',
    );
    expect(first.disposed, isTrue);
    expect(videos.playing, hasLength(1));
    expect(videos.of(reels[2].id).single.playing, isFalse);

    await tester.fling(find.byType(PageView), const Offset(0, 600), 1500);
    await _pumpFor(tester, const Duration(milliseconds: 800));
    expect(videos.playing, hasLength(1));
    expect(videos.playing.single.url.path, contains(reels[0].id));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap turns the sound on and off', (tester) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    final now = videos.playing.single;
    expect(now.volume, 0);

    await tester.tapAt(const Offset(150, 300));
    await _pumpFor(tester, const Duration(milliseconds: 500));
    expect(now.volume, 1);
    expect(find.bySemanticsLabel('Sound on'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Sound on'));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(now.volume, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('holding pauses the clip and letting go plays on', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    final now = videos.playing.single;

    final hold = await tester.startGesture(const Offset(150, 300));
    await _pumpFor(tester, const Duration(milliseconds: 700));
    expect(now.playing, isFalse);
    expect(now.disposed, isFalse);

    await hold.up();
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(now.playing, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the progress track follows the clip', (tester) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    videos.playing.single.tick(const Duration(seconds: 2));
    await _pumpFor(tester, const Duration(milliseconds: 700));
    final track = tester.widget<Semantics>(
      find.byWidgetPredicate(
        (w) => w is Semantics && w.properties.label == 'Playback position',
      ),
    );
    expect(track.properties.value, '40 percent');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a clip that fails shows retry on the poster', (tester) async {
    final reels = await _reels();
    final videos = FakeReelVideos()..failing.add(reels[0].id);
    await _pump(tester, videos);
    expect(find.bySemanticsLabel('Tap to retry'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Tap to retry'));
    await _pumpFor(tester, const Duration(milliseconds: 500));
    expect(find.bySemanticsLabel('Tap to retry'), findsNothing);
    expect(videos.playing, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion shows the poster and a play glyph', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos, reducedMotion: true);
    expect(videos.created, isEmpty, reason: 'nothing autoplays or preloads');
    expect(find.bySemanticsLabel('Play'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Play'));
    await _pumpFor(tester, const Duration(milliseconds: 500));
    expect(videos.playing, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a Reel without a manifest draws its poster and no player', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos, withVideo: false);
    expect(videos.created, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
