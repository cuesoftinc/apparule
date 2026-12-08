import 'dart:async' show Completer;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/boot_app.dart';
import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;
import 'ads_serving_test.dart' show post;

// A store build whose store may not sell promotion (buy_promotion false):
// every way to buy a boost is gone, and existing campaigns stay readable.

const Capabilities _storeBuild = Capabilities.unreachable;

const Size _phone = Size(393, 852);
const Size _ipadPortrait = Size(744, 1133);

/// An ads fake whose appeal a person already answered.
class _AnsweredAds extends AdsRepositoryFake {
  _AnsweredAds() : super(viewer: ViewerPersona.designer.username);

  @override
  Future<Campaign> appeal(String id) async => throw ApiFailure(
    'A person has already looked at this ad',
    status: 409,
    code: 'campaign_not_editable',
  );
}

/// An ads fake whose signed-in account is the designer [username].
class _DesignerAds extends AdsRepositoryFake {
  _DesignerAds(this.username) : super(viewer: username);

  final String username;

  @override
  Future<AdViewer> viewer() async =>
      AdViewer(username: username, isDesigner: true);
}

Future<AdsRepositoryFake> _open(
  WidgetTester tester,
  String path, {
  required Capabilities report,
  Size size = _phone,
  AdsRepositoryFake? ads,
  ViewerPersona persona = ViewerPersona.designer,
}) async {
  useWindow(tester, size);
  final fake = ads ?? AdsRepositoryFake(viewer: persona.username);
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: persona,
    reducedMotion: true,
    preferences: <String, Object>{'capture_guide_seen': true},
    adsRepository: fake,
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    overrides: [capabilitiesProvider.overrideWith((ref) async => report)],
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
  return fake;
}

Future<Campaign> _approvedUnpaid(AdsRepositoryFake ads) async {
  final made = await ads.create(
    AdDraft(
      name: 'Adire shirt',
      placements: const <AdPlacement>[AdPlacement.feed],
      audience: const AudienceDraft(),
      currency: 'NGN',
      budgetMinor: 3200000,
      startsAt: DateTime(2026, 12, 20, 9),
      endsAt: DateTime(2026, 12, 27, 9),
      postId: 'post-1',
    ),
  );
  expect(made.status, CampaignStatus.approved);
  expect(made.paid, isFalse);
  return made;
}

void main() {
  for (final (name, size) in <(String, Size)>[
    ('phone', _phone),
    ('iPad portrait', _ipadPortrait),
  ]) {
    group('a store build on $name', () {
      testWidgets('the Ads Manager lists campaigns, nothing to buy or pay', (
        tester,
      ) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        await _approvedUnpaid(ads);
        await _open(tester, '/ads', report: _storeBuild, size: size, ads: ads);
        expect(find.text('Your Campaigns'), findsOneWidget);
        expect(find.text('Ivory Mermaid Promotion'), findsOneWidget);
        expect(find.text('Adire shirt'), findsOneWidget);
        expect(find.text('New Campaign'), findsNothing);
        expect(find.text('Receipts'), findsNothing);
        // Nothing here can make an unpaid ad start.
        expect(find.textContaining('Starts'), findsNothing);
      });

      testWidgets('an empty Ads Manager offers no boost', (tester) async {
        await _open(
          tester,
          '/ads',
          report: _storeBuild,
          size: size,
          persona: ViewerPersona.shopper,
        );
        expect(find.text('No campaigns'), findsOneWidget);
        expect(find.text('Boosting posts isn’t available.'), findsOneWidget);
        expect(find.textContaining('yet'), findsNothing);
        expect(find.text('Boost a Look'), findsNothing);
      });

      testWidgets('a running campaign shows status and results only', (
        tester,
      ) async {
        await _open(
          tester,
          '/ads/cmp-adaora-mermaid',
          report: _storeBuild,
          size: size,
        );
        expect(find.text('Campaign Detail'), findsOneWidget);
        expect(find.text('Reached'), findsOneWidget);
        expect(find.text('Reach per Day'), findsOneWidget);
        expect(find.text('Pause Campaign'), findsNothing);
        expect(find.text('End'), findsNothing);
        expect(find.text('Add Budget'), findsNothing);
      });

      testWidgets('a paused campaign is not told to resume', (tester) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        await ads.pause('cmp-adaora-mermaid');
        await _open(
          tester,
          '/ads/cmp-adaora-mermaid',
          report: _storeBuild,
          size: size,
          ads: ads,
        );
        expect(find.text('Your ad is paused'), findsOneWidget);
        expect(
          find.text('People cannot see it while it is paused.'),
          findsOneWidget,
        );
        expect(find.textContaining('resume'), findsNothing);
        expect(find.text('Resume Campaign'), findsNothing);
        expect(find.text('End'), findsNothing);
      });

      testWidgets('an approved ad is shown without Pay or a pay prompt', (
        tester,
      ) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        final made = await _approvedUnpaid(ads);
        await _open(
          tester,
          '/ads/${made.id}/review',
          report: _storeBuild,
          size: size,
          ads: ads,
        );
        expect(find.text('Approved'), findsWidgets);
        expect(find.text('Your ad passed our check.'), findsOneWidget);
        expect(find.textContaining('Pay'), findsNothing);
        expect(find.textContaining('Starts'), findsNothing);
        expect(find.text('What Happens Next'), findsNothing);
      });

      testWidgets('a rejected ad shows its reason and Ask for Another Look', (
        tester,
      ) async {
        await _open(
          tester,
          '/ads/cmp-adaora-corset/review',
          report: _storeBuild,
          size: size,
        );
        expect(find.text('Not approved'), findsOneWidget);
        expect(
          find.text(
            'Something in this ad breaks our rules. If you think we got it '
            'wrong, ask for another look.',
          ),
          findsOneWidget,
        );
        expect(find.text('Ask for Another Look'), findsOneWidget);
        // Nothing asks for a fix this build cannot make.
        expect(find.text('Needs changes'), findsNothing);
        expect(find.text('How to Fix It'), findsNothing);
        expect(find.text('Send the ad again for review'), findsNothing);
        expect(find.textContaining('send it again'), findsNothing);
        expect(find.text('Edit Ad'), findsNothing);
      });

      testWidgets('an answered appeal is not told to edit and resend', (
        tester,
      ) async {
        await _open(
          tester,
          '/ads/cmp-adaora-corset/review',
          report: _storeBuild,
          size: size,
          ads: _AnsweredAds(),
        );
        await tester.tap(find.text('Ask for Another Look'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(
          find.text(
            'A person already looked at this ad, so its answer stands.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Edit it'), findsNothing);
        await tester.pumpAndSettle(const Duration(seconds: 5));
      });

      testWidgets('every buy route opens the quiet state, never a form', (
        tester,
      ) async {
        for (final path in <String>[
          '/ads/new',
          '/ads/cmp-adaora-corset/edit',
          '/ads/cmp-adaora-mermaid/pay',
          '/ads/cmp-adaora-mermaid/add-budget',
          '/ads/cmp-adaora-mermaid/end',
          '/ads/receipts',
        ]) {
          await _open(tester, path, report: _storeBuild, size: size);
          expect(
            find.text('Boosting posts isn’t available'),
            findsOneWidget,
            reason: path,
          );
          expect(find.text('Total Budget'), findsNothing, reason: path);
          expect(find.textContaining('Pay ₦'), findsNothing, reason: path);
          expect(find.text('End Campaign'), findsNothing, reason: path);
          expect(find.text('Ad Receipts'), findsNothing, reason: path);
        }
      });

      testWidgets('Settings lists Ads only for a designer with a campaign', (
        tester,
      ) async {
        await _open(tester, '/settings', report: _storeBuild, size: size);
        expect(find.text('Ads'), findsOneWidget);
        expect(find.text('Your campaigns and their results'), findsOneWidget);
        expect(find.text('Campaigns, budgets and receipts'), findsNothing);
      });

      testWidgets('Settings lists no Ads for a designer with none', (
        tester,
      ) async {
        await _open(
          tester,
          '/settings',
          report: _storeBuild,
          size: size,
          ads: _DesignerAds('newdesigner'),
        );
        expect(find.text('Account and Data'), findsWidgets);
        expect(find.text('Ads'), findsNothing);
      });
    });
  }

  testWidgets('where promotion is sold, a designer with none still has Ads', (
    tester,
  ) async {
    await _open(
      tester,
      '/settings',
      report: Capabilities.all,
      ads: _DesignerAds('newdesigner'),
    );
    expect(find.text('Ads'), findsOneWidget);
    expect(find.text('Campaigns, budgets and receipts'), findsOneWidget);
  });

  group('Boost Post in the own post ⋯', () {
    for (final (label, report, boost) in <(String, Capabilities?, Matcher)>[
      ('is offered where promotion is sold', Capabilities.all, findsOneWidget),
      ('is gone in a store build', _storeBuild, findsNothing),
      ('is gone while the server has not answered', null, findsNothing),
    ]) {
      testWidgets(label, (tester) async {
        useWindow(tester, const Size(393, 1400));
        await tester.pumpApp(
          SingleChildScrollView(
            child: PostFeedCard(post: post, ring: StoryRingKind.seen),
          ),
          adsRepository: _DesignerAds(post.designer.username),
          reducedMotion: true,
          overrides: [
            capabilitiesProvider.overrideWith(
              (ref) => report == null
                  ? Completer<Capabilities>().future
                  : Future<Capabilities>.value(report),
            ),
          ],
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.bySemanticsLabel('More options').first);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Copy Link'), findsOneWidget);
        expect(find.text('Boost Post'), boost);
      });
    }
  });

  testWidgets("a store build draws no ⋯ on a designer's own Reel", (
    tester,
  ) async {
    final first = (await ReelRepositoryFake().reels()).first;
    useWindow(tester, _phone);
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: ReelRepositoryFake(),
      adsRepository: _DesignerAds(first.designer),
      overrides: [
        capabilitiesProvider.overrideWith((ref) async => _storeBuild),
      ],
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(first.displayName), findsWidgets);
    expect(find.bySemanticsLabel('More options'), findsNothing);
    expect(find.text('Boost Reel'), findsNothing);
  });
}
