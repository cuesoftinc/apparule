import 'dart:typed_data';

import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/visible_fraction.dart';
import 'package:apparule/src/core/video/reduced_data.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/fake_reel_video.dart';
import '../../../helpers/pump_app.dart';

const String _a = 'http://media.test/a/master.m3u8';
const String _b = 'http://media.test/b/master.m3u8';

ImageProvider<Object> _poster() => MemoryImage(_pixel);

final Uint8List _pixel = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);

Widget _video({
  String? url = _a,
  bool play = true,
  bool paused = false,
  bool muted = true,
  double priority = 1,
  ValueChanged<double?>? onProgress,
  ValueChanged<bool>? onBuffering,
}) => SizedBox(
  width: 100,
  height: 177,
  child: ReelVideo(
    poster: _poster(),
    url: url,
    play: play,
    paused: paused,
    muted: muted,
    priority: priority,
    onProgress: onProgress,
    onBuffering: onBuffering,
  ),
);

/// Mounts [first] once and returns the notifier that swaps what it shows, so
/// a test changes the widget's props without rebuilding the app around it.
Future<ValueNotifier<Widget>> _mount(
  WidgetTester tester,
  FakeReelVideos videos,
  Widget first, {
  bool reducedMotion = false,
  List<Override> extra = const <Override>[],
}) async {
  final shown = ValueNotifier<Widget>(first);
  addTearDown(shown.dispose);
  await tester.pumpApp(
    ValueListenableBuilder<Widget>(
      valueListenable: shown,
      builder: (context, widget, _) => widget,
    ),
    overrides: [videos.override, ...extra],
    reducedMotion: reducedMotion,
  );
  return shown;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('poster first, then the clip once a frame is drawn', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    final progress = <double?>[];
    await _mount(tester, videos, _video(onProgress: progress.add));
    await _settle(tester);

    expect(videos.created, hasLength(1));
    final c = videos.created.single;
    expect(c.playing, isTrue);
    expect(c.looping, isTrue);
    expect(c.volume, 0, reason: 'autoplay is muted');
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    expect(opacity(), 0, reason: 'the poster shows before the first frame');

    c.tick(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(), 1);
    expect(progress.last, closeTo(0.1, 0.001));
  });

  testWidgets('sound follows muted; a hold pauses and letting go plays', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    final shown = await _mount(tester, videos, _video());
    await _settle(tester);
    final c = videos.created.single;

    shown.value = _video(muted: false);
    await _settle(tester);
    expect(c.volume, 1);

    shown.value = _video(muted: false, paused: true);
    await _settle(tester);
    expect(c.playing, isFalse);
    expect(c.disposed, isFalse, reason: 'a hold keeps the player');

    shown.value = _video(muted: false);
    await _settle(tester);
    expect(c.playing, isTrue);
  });

  testWidgets('off screen parks the player paused; back on, it resumes '
      'where it stopped without loading again', (tester) async {
    final videos = FakeReelVideos();
    final shown = await _mount(tester, videos, _video());
    await _settle(tester);
    final c = videos.created.single;
    expect(c.playing, isTrue);
    c.tick(const Duration(seconds: 2));

    shown.value = _video(play: false);
    await _settle(tester);
    expect(c.playing, isFalse);
    expect(c.disposed, isFalse, reason: 'parked in the pool');

    shown.value = _video();
    await _settle(tester);
    expect(videos.created, hasLength(1), reason: 'the parked player returns');
    expect(c.playing, isTrue);
    expect(c.value.position, const Duration(seconds: 2));
  });

  testWidgets('the pool keeps two parked players and disposes the oldest', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    final shown = await _mount(tester, videos, _video(url: 'http://m.test/0'));
    await _settle(tester);
    for (var i = 1; i <= 3; i++) {
      shown.value = _video(url: 'http://m.test/$i');
      await _settle(tester);
    }
    expect(videos.created, hasLength(4));
    expect(videos.of('/0').single.disposed, isTrue);
    expect(videos.of('/1').single.disposed, isFalse);
    expect(videos.of('/2').single.disposed, isFalse);
    expect(videos.live, hasLength(3), reason: 'two parked and the one playing');
    expect(videos.playing.single.url.toString(), 'http://m.test/3');
  });

  testWidgets('a covered tab (tickers off) releases the player', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    Widget tab({required bool on}) => TickerMode(enabled: on, child: _video());
    final shown = await _mount(tester, videos, tab(on: true));
    await _settle(tester);
    expect(videos.playing, hasLength(1));

    shown.value = tab(on: false);
    await _settle(tester);
    expect(videos.playing, isEmpty);

    shown.value = tab(on: true);
    await _settle(tester);
    expect(videos.playing, hasLength(1));
    expect(videos.created, hasLength(1), reason: 'the same player resumes');
  });

  testWidgets('an interruption (inactive) pauses and resumes the same player', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, _video());
    await _settle(tester);
    final c = videos.created.single..tick(const Duration(seconds: 1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _settle(tester);
    expect(c.playing, isFalse);
    expect(c.disposed, isFalse);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(c.playing, isTrue);
    expect(c.value.position, const Duration(seconds: 1));
    expect(videos.created, hasLength(1));
  });

  testWidgets('the app in the background releases the player', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, _video());
    await _settle(tester);
    expect(videos.playing, hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    expect(videos.live, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(videos.playing, hasLength(1));
  });

  testWidgets('only the highest priority plays, the rest hold a poster', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    Widget two({required double a, required double b}) => Column(
      children: <Widget>[
        _video(priority: a),
        _video(url: _b, priority: b),
      ],
    );
    final shown = await _mount(tester, videos, two(a: 0.9, b: 0.7));
    await _settle(tester);
    expect(videos.playing.map((c) => c.url.toString()), <String>[_a]);
    expect(videos.of('/b/'), isEmpty, reason: 'the loser never opens a player');

    shown.value = two(a: 0.5, b: 0.8);
    await _settle(tester);
    await _settle(tester);
    expect(videos.playing.map((c) => c.url.toString()), <String>[_b]);
    expect(videos.of('/a/').single.playing, isFalse);
  });

  testWidgets('a clip that cannot open shows retry, and retry plays it', (
    tester,
  ) async {
    final videos = FakeReelVideos()..failing.add('/a/');
    await _mount(tester, videos, _video());
    await _settle(tester);
    expect(find.bySemanticsLabel('Tap to retry'), findsOneWidget);
    expect(videos.live, isEmpty);

    await tester.tap(find.bySemanticsLabel('Tap to retry'));
    await _settle(tester);
    expect(find.bySemanticsLabel('Tap to retry'), findsNothing);
    expect(videos.created, hasLength(2));
    expect(videos.playing, hasLength(1));
  });

  testWidgets('a playback error shows retry', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, _video());
    await _settle(tester);
    videos.created.single.fail();
    await _settle(tester);
    expect(find.bySemanticsLabel('Tap to retry'), findsOneWidget);
    expect(videos.live, isEmpty);
  });

  testWidgets('waiting for the first frame reports buffering', (tester) async {
    final videos = FakeReelVideos();
    final waiting = <bool>[];
    await _mount(tester, videos, _video(onBuffering: waiting.add));
    await _settle(tester);
    expect(waiting, <bool>[true]);

    videos.created.single.tick(const Duration(milliseconds: 100));
    await _settle(tester);
    expect(waiting, <bool>[true, false]);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('reduced motion: poster and play glyph, a tap starts it', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, _video(), reducedMotion: true);
    await _settle(tester);
    expect(videos.created, isEmpty);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(find.text('Reduce Motion is on'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Play'));
    await _settle(tester);
    expect(videos.playing, hasLength(1));
    expect(find.bySemanticsLabel('Play'), findsNothing);
  });

  testWidgets('no URL shows the poster alone', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, _video(url: null));
    await _settle(tester);
    expect(videos.created, isEmpty);
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('platform reduced data: poster and play glyph, a tap starts it', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(
      tester,
      videos,
      _video(),
      extra: [reducedDataProvider.overrideWith(_AlwaysReduced.new)],
    );
    await _settle(tester);
    expect(videos.created, isEmpty);
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(find.text('Data saving is on'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Play'));
    await _settle(tester);
    expect(videos.playing, hasLength(1));
  });

  testWidgets('50 feed videos scrolled: one plays, memory stays bounded', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    var peakLive = 0;
    var peakPlaying = 0;
    await tester.pumpApp(
      ListView.builder(
        itemCount: 50,
        itemExtent: 400,
        itemBuilder: (context, i) => VisibleFraction(
          builder: (context, fraction) => ReelVideo(
            poster: _poster(),
            url: 'http://media.test/$i/master.m3u8',
            play: fraction >= 0.5,
            priority: fraction,
          ),
        ),
      ),
      overrides: [videos.override],
    );
    for (var i = 0; i < 49; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await _settle(tester);
      await _settle(tester);
      final live = videos.created.where((c) => !c.disposed).length;
      if (live > peakLive) peakLive = live;
      if (videos.playing.length > peakPlaying) {
        peakPlaying = videos.playing.length;
      }
    }
    // Reports the measured peaks.
    // ignore: avoid_print, the numbers are the test's output.
    print(
      'scrolled 50: ${videos.created.length} players opened, '
      'peak live $peakLive, peak playing $peakPlaying',
    );
    expect(peakPlaying, 1);
    expect(peakLive, lessThanOrEqualTo(3));
  });
}

class _AlwaysReduced extends ReducedData {
  @override
  bool build() => true;
}
