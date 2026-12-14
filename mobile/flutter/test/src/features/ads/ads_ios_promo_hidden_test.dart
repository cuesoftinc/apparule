import 'dart:async' show unawaited;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/boot_app.dart';
import '../../../helpers/capabilities_override.dart';
import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;
import 'ads_screens_test.dart' show scrollSettingsToEnd;
import 'ads_serving_test.dart' show post;

// Apple guideline 3.1.1: on iPhone and iPad no promotion can be bought, even
// where the server says promotion is on. Android is unchanged. Every test
// here gives the app a server that says yes (Capabilities.all).

const Size _phone = Size(393, 852);
const Size _ipadPortrait = Size(744, 1133);

final TargetPlatformVariant _ios = TargetPlatformVariant.only(
  TargetPlatform.iOS,
);
final TargetPlatformVariant _android = TargetPlatformVariant.only(
  TargetPlatform.android,
);

/// The designer [username]'s ads fake and the `/me` account the screens read.
class _DesignerAds extends AdsRepositoryFake {
  _DesignerAds(this.username) : super(viewer: username);

  final String username;

  SignedInViewer get account => SignedInViewer(
    id: 'acct-$username',
    username: username,
    displayName: username,
    isDesigner: true,
    isAdult: true,
  );
}

final AdDraft _adire = AdDraft(
  name: 'Adire shirt',
  placements: const <AdPlacement>[AdPlacement.feed],
  audience: const AudienceDraft(),
  currency: 'NGN',
  budgetMinor: 3200000,
  startsAt: DateTime(2026, 12, 20, 9),
  endsAt: DateTime(2026, 12, 27, 9),
  postId: 'post-1',
);

Future<void> _open(
  WidgetTester tester,
  String path, {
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
    signedInViewer: fake is _DesignerAds ? fake.account : null,
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    overrides: [capabilitiesAre(Capabilities.all)],
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
}

Future<void> _openPostMenu(WidgetTester tester) async {
  useWindow(tester, const Size(393, 1400));
  final ads = _DesignerAds(post.designer.username);
  await tester.pumpApp(
    SingleChildScrollView(
      child: PostFeedCard(post: post, ring: StoryRingKind.seen),
    ),
    adsRepository: ads,
    signedInViewer: ads.account,
    reducedMotion: true,
    overrides: [capabilitiesAre(Capabilities.all)],
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.bySemanticsLabel('More options').first);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
  expect(find.text('Copy Link'), findsOneWidget);
}

void main() {
  group('promoPaymentHidden and the report', () {
    testWidgets(
      'on iOS buying promotion is off in every answer the server gives',
      (tester) async {
        expect(promoPaymentHidden, isTrue);
        for (final report in <CapabilityReport>[
          CapabilityReport.everything,
          const CapabilityReport(
            known: Capabilities.all,
            confirmed: true,
            settled: true,
          ),
          // A cached yes, a read still running and a read that failed.
          const CapabilityReport(known: Capabilities.all, settled: true),
          const CapabilityReport(known: Capabilities.all, reading: true),
          const CapabilityReport(),
        ]) {
          expect(report.allows(Capability.buyPromotion), isFalse);
          expect(report.shows(Capability.buyPromotion), isFalse);
          expect(report.answer(Capability.buyPromotion), CapabilityAnswer.off);
        }
        // Nothing else the server runs is touched.
        expect(
          CapabilityReport.everything.allows(Capability.adsMedia),
          isTrue,
        );
        expect(CapabilityReport.everything.allows(Capability.reels), isTrue);
        expect(
          CapabilityReport.everything.answer(Capability.adsMedia),
          CapabilityAnswer.on,
        );
      },
      variant: _ios,
    );

    testWidgets(
      'on Android the report is the server’s',
      (tester) async {
        expect(promoPaymentHidden, isFalse);
        expect(
          CapabilityReport.everything.allows(Capability.buyPromotion),
          isTrue,
        );
        expect(
          CapabilityReport.everything.shows(Capability.buyPromotion),
          isTrue,
        );
        expect(
          CapabilityReport.everything.answer(Capability.buyPromotion),
          CapabilityAnswer.on,
        );
        const off = CapabilityReport(
          known: Capabilities(buyPromotion: false),
          confirmed: true,
          settled: true,
        );
        expect(off.allows(Capability.buyPromotion), isFalse);
        expect(off.answer(Capability.buyPromotion), CapabilityAnswer.off);
      },
      variant: _android,
    );

    testWidgets(
      'only iOS hides it',
      (tester) async {
        expect(promoPaymentHidden, isFalse);
      },
      variant: const TargetPlatformVariant(<TargetPlatform>{
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.fuchsia,
      }),
    );
  });

  for (final (name, size) in <(String, Size)>[
    ('phone', _phone),
    ('iPad portrait', _ipadPortrait),
  ]) {
    group('iOS on $name, the server says promotion is on', () {
      testWidgets('the Ads Manager lists campaigns with nothing to buy', (
        tester,
      ) async {
        await _open(tester, '/ads', size: size);
        expect(find.text('Your Campaigns'), findsOneWidget);
        expect(find.text('Ivory Mermaid Promotion'), findsOneWidget);
        expect(find.text('New Campaign'), findsNothing);
        expect(find.text('Receipts'), findsNothing);
        expect(find.textContaining('₦'), findsNothing);
      }, variant: _ios);

      testWidgets('an empty Ads Manager has no call to action', (
        tester,
      ) async {
        await _open(
          tester,
          '/ads',
          size: size,
          persona: ViewerPersona.shopper,
        );
        expect(find.text('No campaigns'), findsOneWidget);
        expect(find.text('Boosting posts isn’t available.'), findsOneWidget);
        expect(find.text('Boost a Look'), findsNothing);
        expect(find.text('New Campaign'), findsNothing);
      }, variant: _ios);

      testWidgets('a running campaign shows status and results only', (
        tester,
      ) async {
        await _open(tester, '/ads/cmp-adaora-mermaid', size: size);
        expect(find.text('Campaign Detail'), findsOneWidget);
        expect(find.text('Reached'), findsOneWidget);
        expect(find.text('Add Budget'), findsNothing);
        expect(find.text('Pause Campaign'), findsNothing);
        expect(find.text('Resume Campaign'), findsNothing);
        expect(find.text('End'), findsNothing);
        expect(find.textContaining('₦'), findsNothing);
      }, variant: _ios);

      testWidgets('an approved unpaid ad has no Pay', (tester) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        final made = await ads.create(_adire);
        expect(made.status, CampaignStatus.approved);
        expect(made.paid, isFalse);
        await _open(tester, '/ads/${made.id}/review', size: size, ads: ads);
        expect(find.text('Your ad passed our check.'), findsOneWidget);
        expect(find.textContaining('Pay'), findsNothing);
        expect(find.text('Edit Ad'), findsNothing);
      }, variant: _ios);

      testWidgets('every route that buys opens the quiet state, never a form', (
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
          await _open(tester, path, size: size);
          expect(
            find.text('Boosting posts isn’t available'),
            findsOneWidget,
            reason: path,
          );
          expect(
            find.text('Choose What to Promote'),
            findsNothing,
            reason: path,
          );
          expect(find.text('Total Budget'), findsNothing, reason: path);
          expect(find.textContaining('Pay ₦'), findsNothing, reason: path);
          expect(find.text('Add Budget'), findsNothing, reason: path);
          expect(find.text('Ad Receipts'), findsNothing, reason: path);
        }
      }, variant: _ios);

      testWidgets('Settings lists the Ads row as results only', (
        tester,
      ) async {
        await _open(tester, '/settings', size: size);
        await scrollSettingsToEnd(tester);
        expect(find.text('Ads'), findsOneWidget);
        expect(find.text('Your campaigns and their results'), findsOneWidget);
        expect(find.text('Campaigns, budgets and receipts'), findsNothing);
      }, variant: _ios);
    });
  }

  group('Android is unchanged, the server says promotion is on', () {
    testWidgets('the Ads Manager offers New Campaign and Receipts', (
      tester,
    ) async {
      await _open(tester, '/ads');
      expect(find.text('New Campaign'), findsOneWidget);
      expect(find.text('Receipts'), findsOneWidget);
      expect(find.textContaining('₦'), findsWidgets);
    }, variant: _android);

    testWidgets('an empty Ads Manager offers Boost a Look', (tester) async {
      await _open(tester, '/ads', persona: ViewerPersona.shopper);
      expect(find.text('Boost a Look'), findsOneWidget);
    }, variant: _android);

    testWidgets('a running campaign offers Add Budget', (tester) async {
      await _open(tester, '/ads/cmp-adaora-mermaid');
      expect(find.text('Add Budget'), findsOneWidget);
    }, variant: _android);

    testWidgets('an unpaid approved ad offers Pay', (tester) async {
      final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
      final made = await ads.create(_adire);
      await _open(tester, '/ads/${made.id}/review', ads: ads);
      expect(find.textContaining('Pay ₦'), findsOneWidget);
    }, variant: _android);

    testWidgets('the buy routes open their screens', (tester) async {
      for (final (path, shown) in <(String, String)>[
        ('/ads/new', 'Choose What to Promote'),
        ('/ads/cmp-adaora-mermaid/add-budget', 'Add Budget'),
        ('/ads/receipts', 'Ad Receipts'),
      ]) {
        await _open(tester, path);
        expect(find.text(shown), findsWidgets, reason: path);
        expect(
          find.text('Boosting posts isn’t available'),
          findsNothing,
          reason: path,
        );
      }
    }, variant: _android);

    testWidgets('Settings lists Ads with budgets and receipts', (
      tester,
    ) async {
      await _open(tester, '/settings');
      await scrollSettingsToEnd(tester);
      expect(find.text('Campaigns, budgets and receipts'), findsOneWidget);
    }, variant: _android);
  });

  group('Boost Post in the own post ⋯', () {
    testWidgets('is gone on iOS', (tester) async {
      await _openPostMenu(tester);
      expect(find.text('Boost Post'), findsNothing);
    }, variant: _ios);

    testWidgets('is offered on Android', (tester) async {
      await _openPostMenu(tester);
      expect(find.text('Boost Post'), findsOneWidget);
    }, variant: _android);
  });

  group('the boost sheet opened directly', () {
    testWidgets('sells nothing on iOS', (tester) async {
      await _open(tester, '/');
      unawaited(
        showBoostSheet(
          tester.element(find.byType(Scaffold).first),
          postId: 'post-iyabo-agbada-royal',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Boosting posts isn’t available'), findsOneWidget);
      expect(find.text('Total Budget'), findsNothing);
      expect(find.textContaining('Boost for'), findsNothing);
    }, variant: _ios);

    testWidgets('sells nothing on iOS on an iPad window', (tester) async {
      await _open(tester, '/', size: _ipadPortrait);
      unawaited(
        showBoostSheet(
          tester.element(find.byType(Scaffold).first),
          postId: 'post-iyabo-agbada-royal',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Boosting posts isn’t available'), findsOneWidget);
      expect(find.text('Total Budget'), findsNothing);
    }, variant: _ios);
  });

  group('the own Reel ⋯ (Delete Reel always, Boost Reel off iOS)', () {
    for (final (label, variant, drawn)
        in <(String, TargetPlatformVariant, Matcher)>[
          ('has no Boost Reel on iOS', _ios, findsNothing),
          ('offers Boost Reel on Android', _android, findsOneWidget),
        ]) {
      testWidgets(label, (tester) async {
        final first = (await ReelRepositoryFake().reelsPage()).items.first;
        useWindow(tester, _phone);
        await tester.pumpApp(
          const ReelsScreen(),
          reelRepository: ReelRepositoryFake(),
          adsRepository: _DesignerAds(first.designer),
          signedInViewer: _DesignerAds(first.designer).account,
          overrides: [capabilitiesAre(Capabilities.all)],
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.bySemanticsLabel('More options'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Delete Reel'), findsOneWidget);
        expect(find.text('Boost Reel'), drawn);
      }, variant: variant);
    }
  });
}
