import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/ads/presentation/ad_tracking.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;

/// The ads fake, recording what the screens ask of it.
class RecordingAds extends AdsRepositoryFake {
  final List<String> events = <String>[];
  final List<String> hidden = <String>[];
  final List<(String, String)> reported = <(String, String)>[];

  @override
  Future<void> event(String serveId, {required bool click}) async =>
      events.add('$serveId:${click ? 'click' : 'impression'}');

  @override
  Future<void> hide(String serveId, {String? reason}) async =>
      hidden.add(serveId);

  @override
  Future<void> reportAd(String serveId, {required String reason}) async =>
      reported.add((serveId, reason));
}

const ServedAd ad = ServedAd(
  serveId: 'serve-1',
  advertiser: 'Kola Studio',
  advertiserUsername: 'kola.studio',
  kind: 'promoted_post',
  postId: 'post-1',
  cta: 'view_look',
);

final Post post = Post(
  id: 'post-1',
  designer: const PostDesigner(
    id: 'd1',
    username: 'kola.studio',
    displayName: 'Kola Studio',
  ),
  caption: 'Agbada made for you',
  styleTags: const <String>[],
  media: const <PostMedia>[PostMedia(url: '/missing.jpg', altText: 'Agbada')],
  likeCount: 3,
  commentCount: 1,
  createdAt: DateTime(2026, 12),
  currency: 'GBP',
);

/// A host with a button that opens [open].
Widget host(void Function(BuildContext) open) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () => open(context),
        child: const Text('go'),
      ),
    ),
  ),
);

void main() {
  testWidgets('a sponsored card carries the Sponsored chip and its button', (
    tester,
  ) async {
    useWindow(tester, const Size(393, 1400));
    await tester.pumpApp(
      SingleChildScrollView(
        child: PostFeedCard(post: post, ring: StoryRingKind.seen, ad: ad),
      ),
      adsRepository: RecordingAds(),
      reducedMotion: true,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Sponsored'), findsWidgets);
    expect(find.text('Shop the Look'), findsOneWidget);
    expect(find.text('Repost'), findsNothing);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final width in <double>[320, 393, 600, 1024]) {
      testWidgets('a sponsored card is labelled in ${mode.name} at $width', (
        tester,
      ) async {
        useWindow(tester, Size(width, 1400));
        await tester.pumpApp(
          SingleChildScrollView(
            child: PostFeedCard(post: post, ring: StoryRingKind.seen, ad: ad),
          ),
          adsRepository: RecordingAds(),
          themeMode: mode,
          reducedMotion: true,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Sponsored'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  }

  group('impressions', () {
    testWidgets(
      'are counted once, after one second with half the card on screen',
      (tester) async {
        useWindow(tester, const Size(393, 852));
        final ads = RecordingAds();
        await tester.pumpApp(
          const Scaffold(
            body: AdImpressionTracker(
              serveId: 'serve-1',
              child: SizedBox(width: 393, height: 400),
            ),
          ),
          adsRepository: ads,
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(ads.events, isEmpty, reason: 'not yet a second');
        await tester.pump(const Duration(milliseconds: 900));
        expect(ads.events, <String>['serve-1:impression']);
        await tester.pump(const Duration(seconds: 3));
        expect(ads.events, hasLength(1), reason: 'a serve id counts once');
      },
    );

    testWidgets('are not counted for a card below the screen', (tester) async {
      useWindow(tester, const Size(393, 852));
      final ads = RecordingAds();
      await tester.pumpApp(
        const Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: <Widget>[
                SizedBox(height: 2000),
                AdImpressionTracker(
                  serveId: 'serve-2',
                  child: SizedBox(width: 393, height: 400),
                ),
              ],
            ),
          ),
        ),
        adsRepository: ads,
      );
      await tester.pump(const Duration(seconds: 3));
      expect(ads.events, isEmpty);
    });
  });

  group('Ad Menu', () {
    testWidgets('Hide This Ad hides it and tells the card to go', (
      tester,
    ) async {
      useWindow(tester, const Size(393, 852));
      final ads = RecordingAds();
      var gone = false;
      await tester.pumpApp(
        host(
          (c) => showAdMenu(
            c,
            serveId: 'serve-1',
            ad: ad,
            onHidden: () => gone = true,
          ),
        ),
        adsRepository: ads,
        reducedMotion: true,
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Why Am I Seeing This'), findsOneWidget);
      expect(find.text('Hide This Ad'), findsOneWidget);
      expect(find.text('Report Ad'), findsOneWidget);
      await tester.tap(find.text('Hide This Ad'));
      await tester.pumpAndSettle();
      expect(ads.hidden, <String>['serve-1']);
      expect(gone, isTrue);
    });

    testWidgets('Report Ad files the reason that was picked', (tester) async {
      useWindow(tester, const Size(393, 852));
      final ads = RecordingAds();
      await tester.pumpApp(
        host((c) => showAdMenu(c, serveId: 'serve-1', ad: ad)),
        adsRepository: ads,
        reducedMotion: true,
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report Ad'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('It looks like a scam'));
      await tester.pumpAndSettle();
      expect(ads.reported, <(String, String)>[('serve-1', 'scam')]);
    });
  });

  group('Ad Why', () {
    testWidgets('names the advertiser, the reasons and the two controls', (
      tester,
    ) async {
      useWindow(tester, const Size(393, 852));
      final ads = RecordingAds();
      await tester.pumpApp(
        host((c) => showAdWhy(c, serveId: 'serve-1', ad: ad)),
        adsRepository: ads,
        reducedMotion: true,
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      expect(find.text('Why You See This Ad'), findsOneWidget);
      expect(find.text('Kola Studio'), findsOneWidget);
      expect(find.text('We Picked This Ad for You Because'), findsOneWidget);
      expect(find.textContaining('You follow designers'), findsOneWidget);
      expect(find.text('Use Who I Follow'), findsOneWidget);
      expect(find.text('Use My Location'), findsOneWidget);
      expect(find.text('Hide This Ad'), findsOneWidget);
      expect(find.text('Report Ad'), findsOneWidget);
      await tester.tap(find.byType(AppSwitch).first);
      await tester.pumpAndSettle();
      expect((await ads.controls()).useFollows, isFalse);
      expect((await ads.controls()).useLocation, isTrue);
    });
  });
}
