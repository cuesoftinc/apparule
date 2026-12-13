import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_view_model.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/in_memory_persistence.dart';
import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;
import 'ads_screens_test.dart' show open, scrollSettingsToEnd;
import 'ads_serving_test.dart' show post;

/// The `/me` account [username]: a designer unless [designer] is false, aged
/// 18 and over only when [adult].
SignedInViewer advertiser(
  String username, {
  required bool adult,
  bool designer = true,
}) => SignedInViewer(
  id: 'acct-$username',
  username: username,
  displayName: username,
  isDesigner: designer,
  isAdult: adult,
);

/// ads.go adsEligible: every advertiser route needs a designer profile with
/// age band 18_plus (no band is held to the under-18 rules), so no Ads row,
/// Boost or promotable post is offered to anyone else. Every entry point
/// reads the one `/me` viewer (signedInViewerProvider).
void main() {
  for (final adult in <bool>[true, false]) {
    final who = adult ? 'adult' : 'under 18';
    testWidgets('Settings shows the Ads row: $who', (tester) async {
      await open(
        tester,
        '/settings',
        viewer: advertiser(ViewerPersona.designer.username, adult: adult),
      );
      await scrollSettingsToEnd(tester);
      expect(find.text('Ads'), adult ? findsOneWidget : findsNothing);
    });

    testWidgets("a designer's own post offers Boost Post: $who", (
      tester,
    ) async {
      useWindow(tester, const Size(393, 1400));
      await tester.pumpApp(
        const SingleChildScrollView(child: _OwnPostCard()),
        adsRepository: AdsRepositoryFake(viewer: post.designer.username),
        signedInViewer: advertiser(post.designer.username, adult: adult),
        reducedMotion: true,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.bySemanticsLabel('More options').first);
      await tester.pumpAndSettle();
      expect(find.text('Copy Link'), findsOneWidget);
      expect(find.text('Boost Post'), adult ? findsOneWidget : findsNothing);
    });
  }

  group('the posts a campaign can promote', () {
    Future<int> countFor(SignedInViewer viewer) async {
      final container = ProviderContainer(
        overrides: [
          signedInViewerProvider.overrideWith((ref) async => viewer),
          adsRepositoryProvider.overrideWithValue(
            AdsRepositoryFake(viewer: viewer.username),
          ),
          postRepositoryProvider.overrideWithValue(PostRepositoryFake()),
        ],
      );
      addTearDown(container.dispose);
      final posts = await container.read(adsOwnPostsProvider.future);
      expect(posts.every((p) => viewer.owns(p.designer.username)), isTrue);
      return posts.length;
    }

    const designer = 'maisonadaora';

    test("are an adult designer's own posts", () async {
      expect(await countFor(advertiser(designer, adult: true)), greaterThan(0));
    });

    test('are none for a designer under 18', () async {
      expect(await countFor(advertiser(designer, adult: false)), 0);
    });

    test('are none for an account that is not a designer', () async {
      expect(
        await countFor(advertiser(designer, adult: true, designer: false)),
        0,
      );
    });
  });

  test('turning on the designer side opens the advertiser routes at once '
      'for an adult', () async {
    final earnings = EarningsRepositoryFake(resolveDelay: Duration.zero);
    final container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        viewerPersona: ViewerPersona.shopper,
        earningsRepository: earnings,
      ),
    );
    addTearDown(container.dispose);
    container.listen(signedInViewerProvider, (_, _) {});
    expect(
      (await container.read(signedInViewerProvider.future)).canAdvertise,
      isFalse,
    );
    await container
        .read(designerOnboardingViewModelProvider.notifier)
        .create(username: 'temi.makes', displayName: 'Temi Makes', bio: '');
    expect(
      (await container.read(signedInViewerProvider.future)).canAdvertise,
      isTrue,
    );
  });
}

/// The organic card of [post].
class _OwnPostCard extends StatelessWidget {
  const _OwnPostCard();

  @override
  Widget build(BuildContext context) =>
      PostFeedCard(post: post, ring: StoryRingKind.seen);
}
