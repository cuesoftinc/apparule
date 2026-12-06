import 'dart:typed_data';

import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/features/onboarding/presentation/runway_video.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

final Uint8List _pixel = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00,
  0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
]);

Widget _runway({bool active = true}) => SizedBox(
  width: 393,
  height: 500,
  child: RunwayVideo(
    poster: MemoryImage(_pixel),
    alignment: Alignment.topCenter,
    active: active,
  ),
);

Future<ValueNotifier<Widget>> _mount(
  WidgetTester tester,
  FakeReelVideos videos, {
  bool active = true,
  bool reducedMotion = false,
}) async {
  final shown = ValueNotifier<Widget>(_runway(active: active));
  addTearDown(shown.dispose);
  await tester.pumpApp(
    ValueListenableBuilder<Widget>(
      valueListenable: shown,
      builder: (context, widget, _) => widget,
    ),
    overrides: [videos.override],
    reducedMotion: reducedMotion,
  );
  await _settle(tester);
  return shown;
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

IconData? _glyph(WidgetTester tester) =>
    tester.widget<AppMediaPill>(find.byType(AppMediaPill)).icon;

void main() {
  test('the clock writes minutes and zero-padded seconds', () {
    expect(runwayClock(Duration.zero), '0:00');
    expect(runwayClock(const Duration(milliseconds: 3900)), '0:03');
    expect(runwayClock(const Duration(seconds: 10)), '0:10');
    expect(runwayClock(const Duration(seconds: 67)), '1:07');
    expect(runwayClock(const Duration(seconds: -4)), '0:00');
  });

  testWidgets('plays the bundled clip muted and looped when its page shows, '
      'and the pill reads Pause with the real clock', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos);

    expect(videos.created, hasLength(1));
    final c = videos.created.single;
    expect(c.url.toString(), 'asset:///assets/onboarding/runway.mp4');
    expect(c.playing, isTrue);
    expect(c.looping, isTrue);
    expect(c.volume, 0, reason: 'autoplay is muted');
    expect(_glyph(tester), AppIcons.pause);
    expect(find.bySemanticsLabel('Pause Runway Walk'), findsOneWidget);
    // The fake clip is 5 s long.
    expect(find.text('0:00 / 0:05'), findsOneWidget);

    c.tick(const Duration(milliseconds: 3400));
    await tester.pump();
    expect(find.text('0:03 / 0:05'), findsOneWidget);
  });

  testWidgets('shows the still first and the clip once a frame is drawn', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos);
    double opacity() =>
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;
    expect(opacity(), 0);
    videos.created.single.tick(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(opacity(), 1);
  });

  testWidgets('the pill pauses and resumes the clip', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos);
    final c = videos.created.single;

    await tester.tap(find.text('Runway Walk'));
    await _settle(tester);
    expect(c.playing, isFalse);
    expect(c.pauses, 1);
    expect(_glyph(tester), AppIcons.play);
    expect(find.bySemanticsLabel('Play Runway Walk'), findsOneWidget);

    await tester.tap(find.text('Runway Walk'));
    await _settle(tester);
    expect(c.playing, isTrue);
    expect(_glyph(tester), AppIcons.pause);
    expect(videos.created, hasLength(1), reason: 'the same player resumes');
  });

  testWidgets('a pause the viewer chose survives leaving and returning', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    final shown = await _mount(tester, videos);
    await tester.tap(find.text('Runway Walk'));
    await _settle(tester);
    shown.value = _runway(active: false);
    await _settle(tester);
    shown.value = _runway();
    await _settle(tester);
    expect(videos.created.single.playing, isFalse);
  });

  testWidgets('under reduced motion nothing loads until Play is pressed', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, reducedMotion: true);
    expect(videos.created, isEmpty);
    expect(_glyph(tester), AppIcons.play);

    await tester.tap(find.text('Runway Walk'));
    await _settle(tester);
    expect(videos.created, hasLength(1));
    expect(videos.created.single.playing, isTrue);
    expect(_glyph(tester), AppIcons.pause);
  });

  testWidgets('another page, or the background, pauses it; coming back '
      'plays it again', (tester) async {
    final videos = FakeReelVideos();
    final shown = await _mount(tester, videos);
    final c = videos.created.single;

    shown.value = _runway(active: false);
    await _settle(tester);
    expect(c.playing, isFalse);
    expect(c.disposed, isFalse);
    shown.value = _runway();
    await _settle(tester);
    expect(c.playing, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await _settle(tester);
    expect(c.playing, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await _settle(tester);
    expect(c.playing, isTrue);
  });

  testWidgets('a page that is not on screen starts nothing', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, active: false);
    expect(videos.created, isEmpty);
  });

  testWidgets('the track seeks by tap and drag, and the clock follows', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos);
    final c = videos.created.single;
    final slider = find.bySemanticsLabel('Seek Runway Walk');
    final track = find.byWidgetPredicate(
      (w) => w is SizedBox && w.width == 72 && w.height == 28,
    );
    final rect = tester.getRect(track);
    expect(slider, findsOneWidget);

    // 56 px track inside 8 px of slop: 80 % of it is 40 + 8 px in.
    await tester.tapAt(Offset(rect.left + 8 + 56 * 0.8, rect.center.dy));
    await _settle(tester);
    expect(c.value.position.inMilliseconds, closeTo(4000, 120));
    expect(find.text('0:04 / 0:05'), findsOneWidget);

    await tester.dragFrom(
      Offset(rect.left + 8 + 56 * 0.8, rect.center.dy),
      const Offset(-28, 0),
    );
    await _settle(tester);
    // 28 px back along a 56 px track of a 5 s clip is 2.5 s.
    expect(c.value.position.inMilliseconds, closeTo(1500, 250));
  });

  testWidgets('the screen reader steps the track a second at a time', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final videos = FakeReelVideos();
    await _mount(tester, videos);
    final c = videos.created.single..tick(const Duration(seconds: 2));
    await tester.pump();

    tester.semantics.performAction(
      find.semantics.byLabel('Seek Runway Walk'),
      SemanticsAction.increase,
    );
    await _settle(tester);
    expect(c.value.position, const Duration(seconds: 3));
    tester.semantics.performAction(
      find.semantics.byLabel('Seek Runway Walk'),
      SemanticsAction.decrease,
    );
    await _settle(tester);
    expect(c.value.position, const Duration(seconds: 2));
    handle.dispose();
  });

  testWidgets('releases the player with the widget', (tester) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos);
    final c = videos.created.single;
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(c.disposed, isTrue);
  });

  testWidgets('a clip that cannot play leaves the label alone, with no '
      'control that does nothing', (tester) async {
    final videos = FakeReelVideos()..failing.add('runway');
    await _mount(tester, videos);
    await _settle(tester);
    expect(find.text('Runway Walk'), findsOneWidget);
    expect(find.byType(Icon), findsNothing);
    expect(find.bySemanticsLabel('Seek Runway Walk'), findsNothing);
  });

  testWidgets('keeps the 30 px Media Pill with the clock inside it', (
    tester,
  ) async {
    final videos = FakeReelVideos();
    await _mount(tester, videos, reducedMotion: true);
    final pill = tester.getRect(find.byType(AppMediaPill));
    expect(pill.height, 30);
    expect(pill.left, 16);
    expect(find.text('0:00 / 0:10'), findsOneWidget);
  });
}
