import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/boot_app.dart';
import '../../../helpers/fake_reel_video.dart';
import 'ads_serving_test.dart' show RecordingAds;

const ServedAd _ad = ServedAd(
  serveId: 'serve-reel',
  advertiser: 'Kola Studio',
  advertiserUsername: 'kola.studio',
  kind: 'promoted_post',
  cta: 'view_look',
);

class _Feed implements FeedRepository {
  @override
  Future<List<FeedItem>> forYou({int page = 0}) async {
    if (page > 0) return const <FeedItem>[];
    final reel = (await ReelRepositoryFake().reelsPage()).items.first;
    return <FeedItem>[
      FeedSponsoredItem(
        campaignId: 'serve-reel',
        why: 'Kola Studio',
        reel: reel,
        ad: _ad,
      ),
    ];
  }

  @override
  Future<List<FeedItem>> following({int page = 0}) => forYou(page: page);
}

void main() {
  testWidgets('a sponsored Reel in the feed shows the chip, the button and the '
      'Ad Menu, and counts one impression', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ads = RecordingAds();
    await pumpBootedApp(
      tester,
      settle: false,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      feedRepository: _Feed(),
      adsRepository: ads,
      overrides: [FakeReelVideos().override],
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Sponsored'), findsWidgets);
    expect(find.text('Shop the Look'), findsOneWidget);
    expect(ads.events, <String>['serve-reel:impression']);
    // The Reel is taller than the room above the floating bar: scroll its
    // button clear of the bar before the tap.
    await tester.drag(find.text('Sponsored').first, const Offset(0, -300));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Shop the Look'));
    await tester.pump();
    expect(ads.events, contains('serve-reel:click'));
    await tester.pumpWidget(const SizedBox());
  });
}
