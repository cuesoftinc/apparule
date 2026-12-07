import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;
import 'ads_screens_test.dart' show open;
import 'ads_serving_test.dart' show post;

/// An ads fake whose signed-in account is the designer [username], aged 18
/// and over only when [adult].
class _Advertiser extends AdsRepositoryFake {
  _Advertiser(this.username, {required this.adult}) : super(viewer: username);

  final String username;
  final bool adult;

  @override
  Future<AdViewer> viewer() async =>
      AdViewer(username: username, isDesigner: true, isAdult: adult);
}

/// ads.go adsEligible: every advertiser route needs a designer profile with
/// age band 18_plus (no band is held to the under-18 rules), so no Ads row or
/// Boost is offered to anyone else.
void main() {
  test('only an adult designer may advertise', () {
    for (final (designer, adult, may) in <(bool, bool, bool)>[
      (true, true, true),
      (true, false, false),
      (false, true, false),
    ]) {
      expect(
        AdViewer(
          username: 'ada',
          isDesigner: designer,
          isAdult: adult,
        ).canAdvertise,
        may,
        reason: 'designer $designer, adult $adult',
      );
    }
  });

  for (final adult in <bool>[true, false]) {
    testWidgets('Settings shows the Ads row: ${adult ? 'adult' : 'under 18'}', (
      tester,
    ) async {
      await open(
        tester,
        '/settings',
        ads: _Advertiser(ViewerPersona.designer.username, adult: adult),
      );
      expect(find.text('Ads'), adult ? findsOneWidget : findsNothing);
    });

    final who = adult ? 'adult' : 'under 18';
    testWidgets("a designer's own post offers Boost Post: $who", (
      tester,
    ) async {
      useWindow(tester, const Size(393, 1400));
      await tester.pumpApp(
        const SingleChildScrollView(child: _OwnPostCard()),
        adsRepository: _Advertiser(post.designer.username, adult: adult),
        reducedMotion: true,
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.bySemanticsLabel('More options').first);
      await tester.pumpAndSettle();
      expect(find.text('Copy Link'), findsOneWidget);
      expect(find.text('Boost Post'), adult ? findsOneWidget : findsNothing);
    });
  }
}

/// The organic card of [post].
class _OwnPostCard extends StatelessWidget {
  const _OwnPostCard();

  @override
  Widget build(BuildContext context) =>
      PostFeedCard(post: post, ring: StoryRingKind.seen);
}
