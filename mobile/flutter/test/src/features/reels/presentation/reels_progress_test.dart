import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/fake_reel_video.dart';
import '../../../../helpers/pump_app.dart';

/// The sample Reels, each with a manifest.
class _VideoReels extends ReelRepositoryFake {
  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) async {
    final page = await super.reelsPage(following: following, cursor: cursor);
    return PagedPage<Reel>(<Reel>[
      for (final r in page.items)
        r.copyWith(videoAsset: 'http://media.test/${r.id}/master.m3u8'),
    ], page.nextCursor);
  }
}

/// What the bar of the Reel on screen shows, in percent.
int _percent(WidgetTester tester) {
  final player = tester
      .widgetList<ReelPlayer>(find.byType(ReelPlayer))
      .firstWhere((p) => (p.video as ReelVideo).play);
  return (player.progress * 100).round();
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 100)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('the Reel bar follows the player: still while it loads or '
      'buffers, its position while it plays, back to 0 on a swipe', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The first clip loads slowly, as on a weak connection.
    final videos = FakeReelVideos()..slow = Completer<void>();
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: _VideoReels(),
      overrides: [videos.override],
    );
    await _pumpFor(tester, const Duration(milliseconds: 400));
    final first = videos.created.single;

    // Still loading for 3 s: the bar does not count on a clock of its own.
    await _pumpFor(tester, const Duration(seconds: 3));
    expect(_percent(tester), 0, reason: 'no clock runs while it loads');

    // Loaded and playing, no frame yet: still 0.
    videos.slow!.complete();
    videos.slow = null;
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(first.playing, isTrue);
    expect(_percent(tester), 0);
    expect(
      videos.created,
      hasLength(1),
      reason: 'the next Reel waits until this one plays',
    );

    // The clip reports 2 s of its 5 s.
    first.tick(const Duration(seconds: 2));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(_percent(tester), 40);
    expect(videos.created, hasLength(2), reason: 'now the next Reel warms');

    // Buffering: the player stops reporting, and the bar holds.
    await _pumpFor(tester, const Duration(seconds: 2));
    expect(_percent(tester), 40);

    first.tick(const Duration(milliseconds: 3500));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(_percent(tester), 70);

    // The loop starts over: the bar goes back with it.
    first.tick(const Duration(milliseconds: 100));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(_percent(tester), 2);

    // A swipe: the next Reel's bar starts at 0, whatever the last one says.
    await tester.fling(
      find.byType(PageView),
      const Offset(0, -500),
      1500,
    );
    await _pumpFor(tester, const Duration(milliseconds: 800));
    first.tick(const Duration(seconds: 4));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(_percent(tester), 0);
    final second = videos.playing.single;
    expect(second, isNot(first));
    expect(first.playing, isFalse, reason: 'parked for a swipe back');

    second.tick(const Duration(seconds: 1));
    await _pumpFor(tester, const Duration(milliseconds: 200));
    expect(_percent(tester), 20);

    await tester.pumpWidget(const SizedBox());
  });
}
