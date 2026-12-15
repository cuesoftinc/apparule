import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository_api.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reel_engagement.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/fake_reel_video.dart';

/// A feed Reel card as GET /api/v1/feed answers it: the card carries its
/// playlist under `playback`, as the Reels player's read does.
Map<String, dynamic> _reelCard(String id) => <String, dynamic>{
  'id': id,
  'kind': 'reel',
  'designer': <String, dynamic>{
    'id': 'd-$id',
    'username': 'ada$id',
    'display_name': 'Ada $id',
  },
  'caption': 'Runway $id',
  'style_tags': <String>[],
  'media': <Map<String, dynamic>>[],
  'like_count': 0,
  'comment_count': 0,
  'view_count': 0,
  'repost_count': 0,
  'reposted': false,
  'duration_ms': 8000,
  'created_at': '2026-12-14T10:00:00Z',
  'playback': <String, dynamic>{
    'state': 'ready',
    'manifest_url': 'http://media.test/$id/master.m3u8',
    'poster_url': 'http://media.test/$id/poster.jpg',
  },
};

class _ApiFeed implements FeedRepository {
  @override
  Future<List<FeedItem>> forYou({int page = 0}) async => page > 0
      ? const <FeedItem>[]
      : <FeedItem>[
          for (final id in <String>['r1', 'r2'])
            feedItemFromJson(_reelCard(id)),
        ];

  @override
  Future<List<FeedItem>> following({int page = 0}) => forYou(page: page);
}

Future<void> _pumpFor(WidgetTester tester, Duration d) async {
  for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 50)) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Finder get _feedList => find
    .byWidgetPredicate((w) => w is Scrollable && w.axis == Axis.vertical)
    .first;

void main() {
  testWidgets('a feed Reel from the API autoplays muted when visible, and the '
      'Sound Toggle sets the volume of the playing and the pooled player', (
    tester,
  ) async {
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
      feedRepository: _ApiFeed(),
      overrides: [videos.override],
    );
    await _pumpFor(tester, const Duration(seconds: 2));

    // Autoplay: the card in view plays its playlist, muted, with no tap.
    expect(videos.playing, hasLength(1));
    final first = videos.playing.single;
    expect(first.url.toString(), 'http://media.test/r1/master.m3u8');
    expect(first.volume, 0);

    // Sound on: the same, already playing player gets the volume.
    final toggle = find.byType(SoundToggle).first;
    expect(tester.widget<SoundToggle>(toggle).onPressed, isNotNull);
    await tester.tap(toggle);
    await _pumpFor(tester, const Duration(milliseconds: 300));
    expect(first.playing, isTrue);
    expect(first.volume, 1);
    expect(tester.widget<SoundToggle>(toggle).muted, isFalse);

    // Scrolled away the player is parked; back, the pooled player resumes.
    await tester.drag(_feedList, const Offset(0, -600));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(first.playing, isFalse);
    await tester.drag(_feedList, const Offset(0, 600));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(videos.playing.single, same(first), reason: 'the pooled player');

    // Muting again reaches the pooled player too.
    await tester.tap(find.byType(SoundToggle).first);
    await _pumpFor(tester, const Duration(milliseconds: 300));
    expect(first.playing, isTrue);
    expect(first.volume, 0);

    await tester.pumpWidget(const SizedBox());
  });

  test('a stored engagement copy never takes the playlist away', () {
    Reel reelOf(Map<String, dynamic> json) =>
        (feedItemFromJson(json) as FeedReelItem).reel;
    final fresh = reelOf(_reelCard('r1'));
    // Liked on a card read without its playlist (the feed before the fix).
    final liked = reelOf(<String, dynamic>{
      ..._reelCard('r1'),
      'liked': true,
      'like_count': 1,
      'playback': <String, dynamic>{'state': 'ready'},
    });
    final shown = ReelEngagement.over(fresh, liked);
    expect(shown.videoAsset, 'http://media.test/r1/master.m3u8');
    expect(shown.liked, isTrue);
    expect(shown.likes, 1);
    expect(ReelEngagement.over(fresh, null), same(fresh));
  });
}
