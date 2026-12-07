import 'dart:async' show unawaited;
import 'dart:ui' show Size;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/viewer_currency.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Image, Scaffold;

import '../../../helpers/boot_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;

/// The ads fake whose first [failures] rate card reads fail.
class _FlakyRates extends AdsRepositoryFake {
  _FlakyRates({this.failures = 0})
    : super(viewer: ViewerPersona.designer.username);

  int failures;
  final List<String?> asked = <String?>[];

  @override
  Future<RateCard> rateCard({String? currency}) async {
    asked.add(currency);
    if (failures > 0) {
      failures--;
      throw StateError('the rate card could not be read');
    }
    return super.rateCard(currency: currency);
  }
}

/// New Campaign opened by a designer whose currency is [viewer], walked to
/// the Budget step.
Future<void> _toBudget(
  WidgetTester tester,
  _FlakyRates ads, {
  String? viewer,
}) async {
  useWindow(tester, const Size(393, 852));
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: ViewerPersona.designer,
    reducedMotion: true,
    preferences: <String, Object>{'capture_guide_seen': true},
    adsRepository: ads,
    earningsRepository: EarningsRepositoryFake(
      viewer: ViewerPersona.designer.username,
      resolveDelay: Duration.zero,
    ),
    overrides: [viewerCurrencyProvider.overrideWithValue(viewer)],
  );
  routerOf(tester).go('/ads/new');
  await tester.pumpAndSettle();
  await tester.tap(find.byType(Image).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Continue'));
  await tester.pumpAndSettle();
  expect(find.text('Set Budget and Dates'), findsOneWidget);
}

void main() {
  testWidgets('with no currency known and no rate card, the Budget step '
      'offers Retry, never an empty picker', (tester) async {
    final ads = _FlakyRates(failures: 1);
    await _toBudget(tester, ads);

    expect(find.text('Could not load ad prices'), findsOneWidget);
    expect(find.text('Currency'), findsNothing);
    expect(find.textContaining(' ()'), findsNothing);
    expect(find.text('Total Budget'), findsNothing);

    // The retry answers a card that names no currency: the viewer picks one.
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(ads.asked, <String?>[null, null]);
    expect(find.text('Choose a currency'), findsOneWidget);
    expect(find.textContaining(' ()'), findsNothing);
    expect(find.text('Total Budget'), findsNothing);

    await tester.tap(find.text('Choose a currency'));
    await tester.pumpAndSettle();
    for (final name in <String>['Naira', 'Dollar', 'Pound', 'Euro']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    await tester.tap(find.text('Pound'));
    await tester.pumpAndSettle();

    expect(ads.asked.last, 'GBP');
    expect(find.text('Pound (£)'), findsOneWidget);
    expect(find.text('Total Budget'), findsOneWidget);
    expect(find.textContaining('Minimum £'), findsOneWidget);
  });

  testWidgets("the viewer's own currency prices the campaign", (tester) async {
    final ads = _FlakyRates();
    await _toBudget(tester, ads, viewer: 'EUR');

    expect(ads.asked.first, 'EUR');
    expect(find.text('Euro (€)'), findsOneWidget);
    expect(find.textContaining('Minimum €'), findsOneWidget);
  });

  testWidgets('a viewer currency ads are not sold in falls back to the '
      "server's card, which names none", (tester) async {
    final ads = _FlakyRates();
    await _toBudget(tester, ads, viewer: 'JPY');

    expect(ads.asked, <String?>['JPY', null]);
    expect(find.text('Choose a currency'), findsOneWidget);
    expect(find.textContaining('¥'), findsNothing);
  });

  group('Boost of a post with no price', () {
    Future<void> boost(
      WidgetTester tester,
      _FlakyRates ads, {
      String? viewer,
    }) async {
      useWindow(tester, const Size(393, 852));
      final posts = PostRepositoryFake(uploadDelay: Duration.zero);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        viewerPersona: ViewerPersona.designer,
        reducedMotion: true,
        preferences: <String, Object>{'capture_guide_seen': true},
        adsRepository: ads,
        postRepository: posts,
        earningsRepository: EarningsRepositoryFake(
          viewer: ViewerPersona.designer.username,
          resolveDelay: Duration.zero,
        ),
        overrides: [viewerCurrencyProvider.overrideWithValue(viewer)],
      );
      final post = await tester.runAsync(
        () => posts.createPost(
          caption: 'Quoted on request',
          media: const <PostMedia>[
            PostMedia(
              url: '/social/looks/iyabo-agbada-royal.jpg',
              altText: 'A look',
            ),
          ],
        ),
      );
      expect(post!.currency, isEmpty);
      unawaited(
        showBoostSheet(
          tester.element(find.byType(Scaffold).first),
          postId: post.id,
        ),
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets("is priced in the viewer's own currency", (tester) async {
      final ads = _FlakyRates();
      await boost(tester, ads, viewer: 'GBP');

      expect(ads.asked.first, 'GBP');
      expect(find.textContaining('Min £'), findsOneWidget);
    });

    testWidgets('with no currency known asks for one, assuming none', (
      tester,
    ) async {
      final ads = _FlakyRates();
      await boost(tester, ads);

      expect(ads.asked, <String?>[null]);
      expect(find.text('Choose a currency'), findsOneWidget);
      expect(find.textContaining('Min '), findsNothing);
      await tester.tap(find.text('Euro'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(ads.asked.last, 'EUR');
      expect(find.textContaining('Min €'), findsOneWidget);
    });
  });
}
