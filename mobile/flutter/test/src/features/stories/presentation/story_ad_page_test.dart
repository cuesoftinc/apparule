import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/stories/presentation/story_ad_page.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Records what the sponsored story group asks of the ads engine.
class _Ads extends AdsRepositoryFake {
  final List<String> events = <String>[];
  final List<String> hidden = <String>[];

  @override
  Future<void> event(String serveId, {required bool click}) async =>
      events.add('$serveId:${click ? 'click' : 'impression'}');

  @override
  Future<void> hide(String serveId, {String? reason}) async =>
      hidden.add(serveId);
}

const ServedAd _ad = ServedAd(
  serveId: 'serve-9',
  advertiser: 'Kola Studio',
  advertiserUsername: 'kola.studio',
  kind: 'story_ad',
  mediaUrl: '/demo/body-render-front.jpg',
  headline: 'Agbada made for you',
  cta: 'view_profile',
);

void main() {
  void useWindow(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _Ads ads, {
    VoidCallback? onNext,
    Duration length = const Duration(seconds: 6),
  }) async {
    useWindow(tester);
    await tester.pumpApp(
      InheritedGoRouter(
        goRouter: GoRouter(
          routes: <RouteBase>[
            GoRoute(path: '/', builder: (_, _) => const SizedBox()),
          ],
        ),
        child: Scaffold(
          body: StoryAdPage(
            ad: _ad,
            active: true,
            onClose: () {},
            onNext: onNext ?? () {},
            length: length,
          ),
        ),
      ),
      adsRepository: ads,
      reducedMotion: true,
    );
    await tester.pump(const Duration(milliseconds: 100));
    return ProviderScope.containerOf(tester.element(find.byType(StoryAdPage)));
  }

  testWidgets('draws the Sponsored chip, the headline and the call to action', (
    tester,
  ) async {
    await pump(tester, _Ads());
    expect(find.text('Sponsored'), findsWidgets);
    expect(find.text('Agbada made for you'), findsOneWidget);
    expect(find.text('View Profile'), findsOneWidget);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final width in <double>[320, 393, 600, 1024]) {
      testWidgets('the Sponsored chip shows in ${mode.name} at $width', (
        tester,
      ) async {
        tester.view
          ..physicalSize = Size(width, 852)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpApp(
          InheritedGoRouter(
            goRouter: GoRouter(
              routes: <RouteBase>[
                GoRoute(path: '/', builder: (_, _) => const SizedBox()),
              ],
            ),
            child: Scaffold(
              body: StoryAdPage(
                ad: _ad,
                active: true,
                onClose: () {},
                onNext: () {},
                length: const Duration(seconds: 6),
              ),
            ),
          ),
          adsRepository: _Ads(),
          themeMode: mode,
          reducedMotion: true,
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.text('Sponsored'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('counts one impression after a second and moves on after six', (
    tester,
  ) async {
    final ads = _Ads();
    var moved = 0;
    await pump(tester, ads, onNext: () => moved++);
    await tester.pump(const Duration(milliseconds: 600));
    expect(ads.events, isEmpty, reason: 'not yet a second');
    await tester.pump(const Duration(milliseconds: 600));
    expect(ads.events, <String>['serve-9:impression']);
    await tester.pump(const Duration(seconds: 6));
    expect(ads.events, hasLength(1), reason: 'a serve counts once');
    expect(moved, 1);
  });

  testWidgets('the call to action reports a click', (tester) async {
    final ads = _Ads();
    await pump(tester, ads);
    await tester.tap(find.text('View Profile'));
    await tester.pump();
    expect(ads.events, contains('serve-9:click'));
  });

  testWidgets('Hide This Ad hides it, drops its ring and moves on', (
    tester,
  ) async {
    final ads = _Ads();
    var moved = 0;
    final container = await pump(
      tester,
      ads,
      onNext: () => moved++,
      length: const Duration(hours: 1),
    );
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is MediaAction && w.kind == MediaActionKind.menu,
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.tap(find.text('Hide This Ad'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(ads.hidden, <String>['serve-9']);
    expect(container.read(hiddenStoryAdsProvider), contains('serve-9'));
    expect(moved, 1);
  });
}
