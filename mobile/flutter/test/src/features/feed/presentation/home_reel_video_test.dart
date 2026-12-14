import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/fake_reel_video.dart';

/// Three Reels in a row, each with a ready manifest.
class _Feed implements FeedRepository {
  @override
  Future<List<FeedItem>> forYou({int page = 0}) async {
    if (page > 0) return const <FeedItem>[];
    final reels = (await ReelRepositoryFake().reelsPage()).items;
    return <FeedItem>[
      for (final r in reels.take(3))
        FeedReelItem(
          r.copyWith(videoAsset: 'http://media.test/${r.id}/master.m3u8'),
        ),
    ];
  }

  @override
  Future<List<FeedItem>> following({int page = 0}) => forYou(page: page);
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 50)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('the Reel card in view plays muted, one at a time, and stops '
      'when it scrolls away', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final videos = FakeReelVideos();
    await pumpBootedApp(
      tester,
      settle: false,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      feedRepository: _Feed(),
      overrides: [videos.override],
    );
    await _pumpFor(tester, const Duration(seconds: 2));

    expect(videos.playing, hasLength(1));
    final first = videos.playing.single;
    expect(first.volume, 0);

    await tester.drag(
      find
          .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
          .first,
      const Offset(0, -520),
    );
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(videos.playing, hasLength(1));
    expect(videos.playing.single, isNot(first));
    expect(first.playing, isFalse, reason: 'scrolled away, it pauses');

    await tester.pumpWidget(const SizedBox());
  });
}
