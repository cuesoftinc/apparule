import 'dart:ui' show Offset, Size;

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/ads/data/iap_store.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show EditableText, ListView, Scrollable;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/boot_app.dart';
import '../../adaptive/adaptive_helpers.dart' show useWindow;

/// Settings builds its rows lazily: scrolls to the last row so every row is
/// built.
Future<void> scrollSettingsToEnd(WidgetTester tester) async {
  await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
  await tester.pumpAndSettle();
}

/// Boots the app signed in as the designer, over one shared ads fake, at the
/// phone width, and opens [path]. [viewer] stands in for `/me`.
Future<AdsRepositoryFake> open(
  WidgetTester tester,
  String path, {
  AdsRepositoryFake? ads,
  ViewerPersona persona = ViewerPersona.designer,
  SignedInViewer? viewer,
  List<Override> overrides = const <Override>[],
  IapStore? iapStore,
}) async {
  useWindow(tester, const Size(393, 852));
  final fake = ads ?? AdsRepositoryFake(viewer: persona.username);
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: persona,
    signedInViewer: viewer,
    reducedMotion: true,
    preferences: <String, Object>{'capture_guide_seen': true},
    adsRepository: fake,
    iapStore: iapStore,
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    overrides: overrides,
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  refusalTests();
  group('Ads Manager', () {
    testWidgets("lists the designer's campaigns with their status and spend", (
      tester,
    ) async {
      await open(tester, '/ads');
      expect(find.text('Your Campaigns'), findsOneWidget);
      expect(find.text('Receipts'), findsOneWidget);
      expect(find.text('New Campaign'), findsOneWidget);
      expect(find.text('Ivory Mermaid Promotion'), findsOneWidget);
      expect(find.text('Active'), findsWidgets);
      expect(find.textContaining('₦8,400 of ₦12,500'), findsWidgets);
    });

    testWidgets('the Ended filter keeps only ended campaigns', (tester) async {
      await open(tester, '/ads');
      // The chip row scrolls: with the test font the last chip is off screen.
      await tester.drag(
        find
            .ancestor(of: find.text('All'), matching: find.byType(ListView))
            .first,
        const Offset(-200, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ended').first);
      await tester.pumpAndSettle();
      expect(find.text('Ivory Mermaid Promotion'), findsNothing);
      expect(find.text('Velvet Cape Season'), findsOneWidget);
      expect(find.text('Ended'), findsWidgets);
    });

    testWidgets('a shopper has no campaigns: the empty state offers a boost', (
      tester,
    ) async {
      await open(tester, '/ads', persona: ViewerPersona.shopper);
      expect(find.text('No campaigns yet'), findsOneWidget);
      expect(find.text('Boost a Look'), findsOneWidget);
    });

    testWidgets('a campaign row opens its detail', (tester) async {
      await open(tester, '/ads');
      await tester.tap(find.text('Ivory Mermaid Promotion'));
      await tester.pumpAndSettle();
      expect(find.text('Campaign Detail'), findsOneWidget);
      expect(find.textContaining('spent'), findsWidgets);
      expect(find.text('Add Budget'), findsOneWidget);
    });
  });

  group('Campaign Detail', () {
    testWidgets('pause stops it and resume brings it back', (tester) async {
      final ads = await open(tester, '/ads/cmp-adaora-mermaid');
      expect(find.text('Pause Campaign'), findsOneWidget);
      await tester.tap(find.text('Pause Campaign'));
      await tester.pumpAndSettle();
      expect(
        (await ads.campaign('cmp-adaora-mermaid')).status,
        CampaignStatus.paused,
      );
      expect(find.text('Resume Campaign'), findsOneWidget);
      expect(find.text('Your ad is paused'), findsOneWidget);
      await tester.tap(find.text('Resume Campaign'));
      await tester.pumpAndSettle();
      expect(
        (await ads.campaign('cmp-adaora-mermaid')).status,
        CampaignStatus.active,
      );
    });

    testWidgets('End shows what ending does, the refund, and ends it', (
      tester,
    ) async {
      final ads = await open(tester, '/ads/cmp-adaora-mermaid');
      await tester.tap(find.text('End').first);
      await tester.pumpAndSettle();
      expect(find.text('End Campaign'), findsWidgets);
      expect(find.text('If You End It'), findsOneWidget);
      expect(find.textContaining('Unspent ₦4,100 is refunded'), findsOneWidget);
      expect(find.text('You cannot restart an ended campaign'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('End Campaign').first,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('End Campaign').first);
      await tester.pumpAndSettle();
      expect(
        (await ads.campaign('cmp-adaora-mermaid')).status,
        CampaignStatus.ended,
      );
      expect(find.text('Campaign Detail'), findsOneWidget);
      expect(find.text('Pause Campaign'), findsNothing);
    });

    testWidgets('Keep Running leaves it as it was', (tester) async {
      final ads = await open(tester, '/ads/cmp-adaora-mermaid/end');
      await tester.tap(find.text('Keep Running'));
      await tester.pumpAndSettle();
      expect(
        (await ads.campaign('cmp-adaora-mermaid')).status,
        CampaignStatus.active,
      );
    });
  });

  group('Add Budget', () {
    testWidgets(
      'an extra budget shows the VAT on top and pays through checkout',
      (tester) async {
        final ads = await open(tester, '/ads/cmp-adaora-mermaid/add-budget');
        expect(find.text('Extra Budget'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).first, '10,000');
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.textContaining('VAT'), findsWidgets);
        expect(find.text('Pay ₦10,750'), findsOneWidget);
        await tester.tap(find.text('Pay ₦10,750'));
        await tester.pumpAndSettle();
        expect(
          (await ads.campaign('cmp-adaora-mermaid')).budgetMinor,
          1250000 + 1000000,
        );
      },
    );
  });

  group('Ad Receipts', () {
    testWidgets('a receipt opens with the VAT as its own line and the total', (
      tester,
    ) async {
      await open(tester, '/ads/receipts');
      expect(find.text('Ad Receipts'), findsOneWidget);
      expect(find.text('All'), findsOneWidget);
      await tester.tap(find.text('Ivory Mermaid Promotion').first);
      await tester.pumpAndSettle();
      expect(find.text('Receipt'), findsOneWidget);
      expect(find.text('Ad Budget'), findsOneWidget);
      expect(find.text('VAT 7.5%'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.textContaining('VAT at 7.5%'), findsOneWidget);
    });
  });
}

/// A fake whose reads fail the way the engine's do.
class _RefusingAds extends AdsRepositoryFake {
  _RefusingAds(this.error);

  final Object error;

  @override
  Future<List<Campaign>> campaigns({CampaignStatus? status}) =>
      Future.error(error);
}

void refusalTests() {
  group('Ads Manager refusals', () {
    testWidgets('a non-designer is told ads are for designers', (tester) async {
      await open(
        tester,
        '/ads',
        ads: _RefusingAds(NoAccessError('no', reason: 'designer_required')),
      );
      expect(find.text('Ads are for designer accounts'), findsOneWidget);
      expect(find.text('Become a Designer'), findsOneWidget);
      expect(find.text('New Campaign'), findsNothing);
    });

    testWidgets('an account under 18 is told ads are not available', (
      tester,
    ) async {
      await open(
        tester,
        '/ads',
        ads: _RefusingAds(NoAccessError('no', reason: 'age_band')),
      );
      expect(
        find.text('Ads aren’t available for your account'),
        findsOneWidget,
      );
      expect(find.text('Become a Designer'), findsNothing);
    });

    testWidgets('a failed read offers Retry', (tester) async {
      final ads = _RefusingAds(StateError('down'));
      await open(tester, '/ads', ads: ads);
      expect(find.text('Could not load your campaigns'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });
  });
}
