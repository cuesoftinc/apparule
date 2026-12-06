import 'dart:async' show unawaited;

import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;

import 'ads_screens_test.dart' show open;

void main() {
  group('Boost Sheet', () {
    testWidgets(
      'boosts a post: budget, days, estimate with VAT, then payment',
      (
        tester,
      ) async {
        final ads = await open(tester, '/');
        final before = (await ads.campaigns()).length;
        unawaited(
          showBoostSheet(
            tester.element(find.byType(Scaffold).first),
            postId: 'post-iyabo-agbada-royal',
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Boost Post'), findsOneWidget);
        expect(find.text('Total Budget'), findsOneWidget);
        expect(find.textContaining('Min ₦'), findsOneWidget);
        expect(find.textContaining('Max ₦'), findsOneWidget);
        expect(find.text('3 Days'), findsOneWidget);
        expect(find.text('7 Days'), findsOneWidget);
        expect(find.text('14 Days'), findsOneWidget);
        expect(find.text('Estimate'), findsOneWidget);
        expect(find.textContaining('VAT'), findsWidgets);
        await tester.tap(find.textContaining('Boost for ₦'));
        await tester.pumpAndSettle();
        expect((await ads.campaigns()).length, before + 1);
        expect(find.text('Campaign Payment'), findsOneWidget);
      },
    );
  });

  group('Campaign Review', () {
    testWidgets('In Review says it is being checked', (tester) async {
      await open(tester, '/ads/cmp-adaora-slip/review');
      expect(find.text('Campaign Review'), findsOneWidget);
      expect(find.text('In Review'), findsWidgets);
      expect(
        find.text('We are checking your ad. This takes up to a day.'),
        findsOneWidget,
      );
      expect(find.text('Back to Campaigns'), findsOneWidget);
      expect(find.textContaining('Pay ₦'), findsNothing);
    });

    testWidgets('Rejected lists the reasons and offers Edit Ad', (
      tester,
    ) async {
      await open(tester, '/ads/cmp-adaora-corset/review');
      expect(find.text('Needs changes'), findsOneWidget);
      expect(find.text('How to Fix It'), findsOneWidget);
      expect(find.text('Edit Ad'), findsOneWidget);
    });

    testWidgets('Approved and unpaid asks for the total with VAT', (
      tester,
    ) async {
      final ads = await open(tester, '/ads');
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
      // The review screen of that campaign: Approved, then Pay.
      await open(tester, '/ads/${made.id}/review', ads: ads);
      expect(find.text('Approved'), findsWidgets);
      expect(
        find.text('Your ad passed our check. Pay to schedule it.'),
        findsOneWidget,
      );
      expect(find.text('Pay ₦34,400'), findsOneWidget);
      await tester.tap(find.text('Pay ₦34,400'));
      await tester.pumpAndSettle();
      expect(find.text('Campaign Payment'), findsOneWidget);
      expect(find.text('VAT 7.5%'), findsOneWidget);
      expect(find.text('Pay ₦34,400'), findsOneWidget);
    });
  });
}
