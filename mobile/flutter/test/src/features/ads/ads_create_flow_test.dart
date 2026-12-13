import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Image, Scrollable;

import 'ads_screens_test.dart' show open;

void main() {
  testWidgets('four steps make a campaign; approved, it is paid with VAT', (
    tester,
  ) async {
    final ads = await open(tester, '/ads/new');
    expect(find.text('Choose What to Promote'), findsOneWidget);
    expect(find.text('People see it labelled Sponsored.'), findsOneWidget);

    // Continue waits for a post and a headline: nothing happens yet.
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Choose What to Promote'), findsOneWidget);

    // A post of the designer's own, and a headline: the caption is offered.
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(find.text('0 of 40 characters'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Who Should See It'), findsOneWidget);
    expect(find.text('Everyone'), findsOneWidget);
    expect(find.text('Followers'), findsOneWidget);
    expect(find.text('Interests'), findsOneWidget);
    expect(find.text('Ankara'), findsOneWidget);
    expect(find.text('Age Range'), findsOneWidget);
    expect(find.text('18 and over'), findsOneWidget);
    expect(find.text('About 4.2k people can see this'), findsOneWidget);
    await tester.tap(find.text('Followers'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Under 1,000 people can see this'), findsOneWidget);
    await tester.tap(find.text('Interests'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('About 4.2k people can see this'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Set Budget and Dates'), findsOneWidget);
    expect(find.text('Nigerian Naira (₦)'), findsNothing);
    expect(find.text('Naira (₦)'), findsOneWidget);
    expect(find.text('Total Budget'), findsOneWidget);
    expect(find.textContaining('Minimum ₦'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Estimate'), findsOneWidget);
    expect(find.textContaining('VAT'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Continue'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.text('Audience'), findsOneWidget);
    expect(find.text('Dates'), findsOneWidget);
    expect(find.text('Budget'), findsOneWidget);
    expect(find.text('VAT 7.5%'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('Ad review takes up to a day'), findsOneWidget);
    final before = (await ads.campaigns()).length;
    await tester.scrollUntilVisible(
      find.text('Submit for Review'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Submit for Review'));
    await tester.pumpAndSettle();

    // Approved on the spot: the payment screen takes the total with VAT.
    expect((await ads.campaigns()).length, before + 1);
    expect(find.text('Campaign Payment'), findsOneWidget);
    expect(find.text('Pay for Ad'), findsOneWidget);
    expect(find.textContaining('VAT'), findsWidgets);
    final pay = find.textContaining(RegExp('^Pay ₦'));
    expect(pay, findsOneWidget);
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('View Campaign'), findsOneWidget);
    expect(
      (await ads.campaigns()).any((c) => c.status == CampaignStatus.scheduled),
      isTrue,
    );
  });

  testWidgets('the Story kind asks for a photo and a button', (tester) async {
    await open(tester, '/ads/new');
    await tester.tap(find.text('Story'));
    await tester.pumpAndSettle();
    expect(find.text('Add Photo'), findsOneWidget);
    expect(find.text('Headline'), findsOneWidget);
  });
}
