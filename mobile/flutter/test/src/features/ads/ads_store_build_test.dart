import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/campaign_row.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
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

// A store build whose store may not sell promotion (buy_promotion false):
// every way to buy a boost is gone, and existing campaigns stay readable.

const Capabilities _storeBuild = Capabilities(buyPromotion: false);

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

  /// The `/me` account the screens read: an adult designer.
  SignedInViewer get account => SignedInViewer(
    id: 'acct-$username',
    username: username,
    displayName: username,
    isDesigner: true,
    isAdult: true,
  );
}

/// The designer's notifications: the ad review notices the server sends a
/// store build, one rejected ad and one approved, unpaid one.
class _AdNotices implements NotificationRepository {
  _AdNotices(this.approvedId);

  final String approvedId;

  @override
  Future<List<AppNotification>> notifications() async => <AppNotification>[
    AppNotification(
      id: 'ntf-ad-rejected',
      kind: NotificationKind.adReview,
      payloadRef: 'cmp-adaora-corset',
      text: "Corset Campaign wasn't approved: the photo is not your own work",
      actorUsername: 'apparule',
      createdAt: DateTime.now().subtract(const Duration(hours: 1)),
    ),
    AppNotification(
      id: 'ntf-ad-approved',
      kind: NotificationKind.adReview,
      payloadRef: approvedId,
      text: 'Adire shirt was approved',
      actorUsername: 'apparule',
      createdAt: DateTime.now().subtract(const Duration(hours: 2)),
    ),
  ];

  @override
  Future<void> markAllRead() async {}

  @override
  Future<void> markOrderKindsRead() async {}

  @override
  Future<void> remove(String id) async {}

  @override
  Future<int> unreadOrderCount() async => 0;
}

Future<AdsRepositoryFake> _open(
  WidgetTester tester,
  String path, {
  required Capabilities report,
  Size size = _phone,
  AdsRepositoryFake? ads,
  ViewerPersona persona = ViewerPersona.designer,
  NotificationRepository? notifications,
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
    notificationRepository: notifications,
    signedInViewer: fake is _DesignerAds ? fake.account : null,
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    overrides: [capabilitiesAre(report)],
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
  return fake;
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

Future<Campaign> _approvedUnpaid(AdsRepositoryFake ads) async {
  final made = await ads.create(_adire);
  expect(made.status, CampaignStatus.approved);
  expect(made.paid, isFalse);
  return made;
}

/// A campaign saved but never sent: a draft, as one left on the web.
Future<Campaign> _draft(AdsRepositoryFake ads) async {
  final made = await ads.create(_adire);
  final draft = await ads.update(made.id, _adire);
  expect(draft.status, CampaignStatus.draft);
  return draft;
}

/// No amount is on screen: the sample campaigns are in naira, so a budget,
/// spend or price would carry ₦.
void _namesNoAmount() {
  expect(find.textContaining('₦'), findsNothing);
}

/// The campaign row on top is information only: no chevron, nothing to tap.
void _rowIsInert() {
  final row = find.byType(CampaignRow);
  expect(row, findsOneWidget);
  expect(
    find.descendant(of: row, matching: find.byIcon(AppIcons.chevronRight)),
    findsNothing,
  );
  expect(
    find.descendant(of: row, matching: find.byType(AppTapArea)),
    findsNothing,
  );
}

/// Nothing on screen promises the ad will run, or names what it costs.
void _promisesNoRun() {
  _namesNoAmount();
  expect(find.text('Campaign Detail'), findsNothing);
  expect(find.textContaining('spent'), findsNothing);
  expect(find.text('Data appears once the ad runs'), findsNothing);
  expect(find.textContaining('starts running'), findsNothing);
  expect(find.textContaining('goes live'), findsNothing);
  expect(find.text('What Happens Next'), findsNothing);
  expect(find.text('Dates'), findsNothing);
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
        // Nothing here can make an unpaid ad start, and no row names an
        // amount.
        expect(find.textContaining('Starts'), findsNothing);
        _namesNoAmount();
        // Scheduled lists only paid ads that will run: none here.
        await tester.tap(find.text('Scheduled'));
        await tester.pumpAndSettle();
        expect(find.text('Adire shirt'), findsNothing);
        expect(find.text('Satin Slip Launch'), findsNothing);
        expect(find.text('No campaigns here.'), findsOneWidget);
        await tester.tap(find.text('All'));
        await tester.pumpAndSettle();
        expect(find.text('Adire shirt'), findsOneWidget);
        expect(find.text('Satin Slip Launch'), findsOneWidget);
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
        expect(find.text('Budget spent'), findsOneWidget);
        _namesNoAmount();
        // The campaign has no post, so its row leads nowhere.
        _rowIsInert();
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
        _namesNoAmount();
        // Its post opens from the row.
        final row = find.byType(CampaignRow);
        expect(
          find.descendant(
            of: row,
            matching: find.byIcon(AppIcons.chevronRight),
          ),
          findsOneWidget,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) => w is PostDetailScreen && w.postId == 'post-1',
          ),
          findsOneWidget,
        );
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
        expect(find.text('Not Approved'), findsOneWidget);
        expect(
          find.text(
            'Something in this ad breaks our rules. If you think we got it '
            'wrong, ask for another look.',
          ),
          findsOneWidget,
        );
        expect(find.text('Ask for Another Look'), findsOneWidget);
        // Nothing asks for a fix this build cannot make.
        expect(find.text('Needs Changes'), findsNothing);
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

      testWidgets('a rejected ad opened as its notification does shows its '
          'review', (tester) async {
        await _open(
          tester,
          '/ads/cmp-adaora-corset',
          report: _storeBuild,
          size: size,
        );
        expect(find.text('Campaign Review'), findsOneWidget);
        expect(find.text('Not Approved'), findsOneWidget);
        expect(find.text('Ask for Another Look'), findsOneWidget);
        expect(find.textContaining('send it again'), findsNothing);
        _promisesNoRun();
        // The ad has no post, so its row leads nowhere.
        _rowIsInert();
      });

      testWidgets('an approved ad opened as its notification does promises '
          'no run', (tester) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        final made = await _approvedUnpaid(ads);
        await _open(
          tester,
          '/ads/${made.id}',
          report: _storeBuild,
          size: size,
          ads: ads,
        );
        expect(find.text('Campaign Review'), findsOneWidget);
        expect(find.text('Your ad passed our check.'), findsOneWidget);
        expect(find.textContaining('Pay'), findsNothing);
        _promisesNoRun();
      });

      testWidgets('an ad in review promises no launch', (tester) async {
        for (final path in <String>[
          '/ads/cmp-adaora-slip/review',
          '/ads/cmp-adaora-slip',
        ]) {
          await _open(tester, path, report: _storeBuild, size: size);
          expect(find.text('Campaign Review'), findsOneWidget, reason: path);
          expect(
            find.text('We are checking your ad. This takes up to a day.'),
            findsOneWidget,
            reason: path,
          );
          _promisesNoRun();
        }
      });

      testWidgets('a draft is left out and says it was not sent', (
        tester,
      ) async {
        final ads = _DesignerAds('newdesigner');
        final draft = await _draft(ads);
        await _open(
          tester,
          '/settings',
          report: _storeBuild,
          size: size,
          ads: ads,
        );
        expect(find.text('Account and Data'), findsWidgets);
        await scrollSettingsToEnd(tester);
        expect(find.text('Ads'), findsNothing);
        routerOf(tester).go('/ads');
        await tester.pumpAndSettle();
        expect(find.text('No campaigns'), findsOneWidget);
        expect(find.text('Adire shirt'), findsNothing);
        routerOf(tester).go('/ads/${draft.id}/review');
        await tester.pumpAndSettle();
        expect(find.text('Draft'), findsWidgets);
        expect(
          find.text('This ad has not been sent for review.'),
          findsOneWidget,
        );
        expect(find.text('In Review'), findsNothing);
        expect(find.textContaining('checking your ad'), findsNothing);
        expect(find.text('Edit Ad'), findsNothing);
        expect(find.text('View Campaign'), findsNothing);
        _promisesNoRun();
      });

      testWidgets('an ended ad with no reach promises no run', (tester) async {
        final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
        final made = await _approvedUnpaid(ads);
        await ads.end(made.id);
        await _open(
          tester,
          '/ads/${made.id}',
          report: _storeBuild,
          size: size,
          ads: ads,
        );
        expect(find.text('Campaign Detail'), findsOneWidget);
        expect(find.text('No reach in the last seven days'), findsOneWidget);
        _namesNoAmount();
        expect(find.text('Data appears once the ad runs'), findsNothing);
        expect(find.textContaining('starts running'), findsNothing);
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
        await scrollSettingsToEnd(tester);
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
        await scrollSettingsToEnd(tester);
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
    await scrollSettingsToEnd(tester);
    expect(find.text('Ads'), findsOneWidget);
    expect(find.text('Campaigns, budgets and receipts'), findsOneWidget);
  });

  testWidgets('the boost sheet opened directly in a store build sells '
      'nothing', (tester) async {
    await _open(tester, '/', report: _storeBuild);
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
  });

  testWidgets('a store build opens each ad review notice on its review', (
    tester,
  ) async {
    final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
    final made = await _approvedUnpaid(ads);
    for (final (notice, shown) in <(String, String)>[
      ("Corset Campaign wasn't approved", 'Not Approved'),
      ('Adire shirt was approved', 'Your ad passed our check.'),
    ]) {
      await _open(
        tester,
        '/notifications',
        report: _storeBuild,
        ads: ads,
        notifications: _AdNotices(made.id),
      );
      await tester.tap(find.textContaining(notice));
      await tester.pumpAndSettle();
      expect(find.text('Campaign Review'), findsOneWidget, reason: notice);
      expect(find.text(shown), findsOneWidget, reason: notice);
      _promisesNoRun();
    }
  });

  testWidgets('where promotion is sold, rows name amounts and Scheduled '
      'lists ads that are not paid yet', (tester) async {
    final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
    await _approvedUnpaid(ads);
    await _open(tester, '/ads', report: Capabilities.all, ads: ads);
    expect(find.textContaining('₦'), findsWidgets);
    await tester.tap(find.text('Scheduled'));
    await tester.pumpAndSettle();
    expect(find.text('Adire shirt'), findsOneWidget);
    expect(find.text('Satin Slip Launch'), findsOneWidget);
    routerOf(tester).go('/ads/cmp-adaora-mermaid');
    await tester.pumpAndSettle();
    expect(find.text('₦8,400 of ₦12,500 spent'), findsOneWidget);
  });

  testWidgets('where promotion is sold, an unpaid ad opened as its '
      'notification does offers Pay', (tester) async {
    final ads = AdsRepositoryFake(viewer: ViewerPersona.designer.username);
    final made = await _approvedUnpaid(ads);
    await _open(tester, '/ads/${made.id}', report: Capabilities.all, ads: ads);
    expect(find.text('Campaign Review'), findsOneWidget);
    expect(find.textContaining('Pay ₦'), findsOneWidget);
    expect(find.text('Campaign Detail'), findsNothing);
  });

  testWidgets('where promotion is sold, a draft is listed and offers Edit Ad', (
    tester,
  ) async {
    final ads = _DesignerAds('newdesigner');
    final draft = await _draft(ads);
    await _open(tester, '/ads', report: Capabilities.all, ads: ads);
    expect(find.text('Adire shirt'), findsOneWidget);
    routerOf(tester).go('/ads/${draft.id}/review');
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsWidgets);
    expect(
      find.text('This ad has not been sent for review. Edit it to send it.'),
      findsOneWidget,
    );
    expect(find.text('Edit Ad'), findsOneWidget);
    expect(find.text('View Campaign'), findsNothing);
    expect(find.text('What Happens Next'), findsNothing);
  });

  group('Boost Post in the own post ⋯', () {
    for (final (label, report, boost) in <(String, Capabilities?, Matcher)>[
      ('is offered where promotion is sold', Capabilities.all, findsOneWidget),
      ('is gone in a store build', _storeBuild, findsNothing),
      (
        'is gone on a cached yes the server has not confirmed',
        null,
        findsNothing,
      ),
    ]) {
      testWidgets(label, (tester) async {
        useWindow(tester, const Size(393, 1400));
        await tester.pumpApp(
          SingleChildScrollView(
            child: PostFeedCard(post: post, ring: StoryRingKind.seen),
          ),
          adsRepository: _DesignerAds(post.designer.username),
          signedInViewer: _DesignerAds(post.designer.username).account,
          reducedMotion: true,
          overrides: [
            if (report == null)
              capabilitiesAre(Capabilities.all, confirmed: false)
            else
              capabilitiesAre(report),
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
      signedInViewer: _DesignerAds(first.designer).account,
      overrides: [capabilitiesAre(_storeBuild)],
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(first.displayName), findsWidgets);
    expect(find.bySemanticsLabel('More options'), findsNothing);
    expect(find.text('Boost Reel'), findsNothing);
  });
}
