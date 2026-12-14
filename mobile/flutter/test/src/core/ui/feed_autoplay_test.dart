import 'dart:typed_data';

import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/visible_fraction.dart';
import 'package:apparule/src/core/video/reduced_data.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/fake_reel_video.dart';
import '../../../helpers/pump_app.dart';

final Uint8List _pixel = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);

const double _viewport = 600;
const double _card = 400;

/// A feed as the Home feed builds one: a 400-high video card after a spacer
/// of [lead], then a second card, in a 600-high list. Each card plays by the
/// feed's rule: once [feedVideoPlaysFrom] of it shows, the most visible
/// first.
Widget _feed(ScrollController scroll, {double lead = 0}) => SizedBox(
  height: _viewport,
  child: ListView(
    controller: scroll,
    children: <Widget>[
      SizedBox(height: lead),
      for (final id in <String>['a', 'b'])
        SizedBox(
          height: _card,
          child: VisibleFraction(
            builder: (context, fraction) => ReelVideo(
              poster: MemoryImage(_pixel),
              url: 'http://media.test/$id/master.m3u8',
              play: fraction >= feedVideoPlaysFrom,
              priority: fraction,
            ),
          ),
        ),
      const SizedBox(height: 2000),
    ],
  ),
);

Future<ScrollController> _pump(
  WidgetTester tester,
  FakeReelVideos videos, {
  double lead = 0,
  List<Override> extra = const <Override>[],
}) async {
  final scroll = ScrollController();
  addTearDown(scroll.dispose);
  await tester.pumpApp(
    _feed(scroll, lead: lead),
    overrides: [videos.override, ...extra],
  );
  await _settle(tester);
  return scroll;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _scrollTo(
  WidgetTester tester,
  ScrollController scroll,
  double offset,
) async {
  scroll.jumpTo(offset);
  await _settle(tester);
}

void main() {
  testWidgets('a feed video plays muted once mostly visible, pauses when '
      'scrolled away, and resumes where it stopped', (tester) async {
    final videos = FakeReelVideos();
    // Card a starts at 360: 240 of its 400 show (60 percent).
    final scroll = await _pump(tester, videos, lead: 360);
    final a = videos.of('/a/').single;
    expect(a.playing, isTrue);
    expect(a.volume, 0, reason: 'feed autoplay is muted');
    a.tick(const Duration(seconds: 3));

    // Half of a shows, all of b: b outranks a, so a pauses and b plays.
    await _scrollTo(tester, scroll, 560);
    expect(a.playing, isFalse);
    expect(videos.playing.single.url.path, contains('/b/'));

    // Back: all of a shows, half of b.
    await _scrollTo(tester, scroll, 360);
    expect(videos.playing.single, a, reason: 'a shows whole again');
    expect(a.value.position, const Duration(seconds: 3));
    expect(videos.of('/a/'), hasLength(1), reason: 'resumed, not reopened');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('under half visible nothing plays', (tester) async {
    final videos = FakeReelVideos();
    // Card a starts at 440: 160 of its 400 show (40 percent).
    await _pump(tester, videos, lead: 440);
    expect(videos.playing, isEmpty);
    expect(videos.created, isEmpty, reason: 'no player opens below half');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('two cards in view: only the most visible plays', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    // a shows 400 of 400, b 200 of 400.
    final scroll = await _pump(tester, videos);
    expect(videos.playing.single.url.path, contains('/a/'));
    // a shows 220 (55 percent), b 380 (95 percent).
    await _scrollTo(tester, scroll, 180);
    expect(videos.playing.single.url.path, contains('/b/'));
    expect(videos.of('/a/').single.playing, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('in the background nothing plays or stays open; back in front '
      'the card plays again', (tester) async {
    final videos = FakeReelVideos();
    await _pump(tester, videos);
    expect(videos.playing, hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await _settle(tester);
    expect(videos.playing, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    expect(videos.live, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(videos.playing, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Low Power or Low Data Mode: no autoplay, a tap plays', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _pump(
      tester,
      videos,
      extra: [reducedDataProvider.overrideWith(_Reduced.new)],
    );
    expect(videos.created, isEmpty);
    expect(find.bySemanticsLabel('Play'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Play').first);
    await _settle(tester);
    expect(videos.playing, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });
}

class _Reduced extends ReducedData {
  @override
  bool build() => true;
}
