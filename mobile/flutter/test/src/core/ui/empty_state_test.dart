import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// The Figma `Empty State` (284:2072) frame is 361 wide: 24 px side and 32 px
/// vertical padding, a 64 px disc with a 28 px glyph, a 22 px title line, a
/// body up to 280 px, a 160 x 44 button, 12 px between the parts.
const double _figmaWidth = 361;

Future<void> _pumpState(WidgetTester tester, Widget state) => tester.pumpApp(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(width: _figmaWidth, child: state),
  ),
);

Finder _disc(IconData icon) => find
    .ancestor(of: find.byIcon(icon), matching: find.byType(Container))
    .first;

Finder get _button => find.byWidgetPredicate(
  (widget) => widget is Container && widget.constraints?.minWidth == 160,
);

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));

void main() {
  group('StateMessage layout (Figma Empty State 284:2072)', () {

    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
    }

  });

  group('EmptyState copy (Figma Empty State instances)', () {
    const copy = <EmptyStateKind, (String, String, String?)>{
      EmptyStateKind.followingFeed: (
        'Follow designers to fill your feed',
        'Posts, Reels and looks from designers you follow show up here.',
        'Find Designers',
      ),
      EmptyStateKind.forYouFeed: (
        'Your feed is warming up',
        'Explore looks and follow designers to shape what you see.',
        'Explore Looks',
      ),
      EmptyStateKind.discover: (
        'No results found',
        'Try a different word, or clear a filter.',
        'Clear Filters',
      ),
      EmptyStateKind.notifications: (
        'No notifications yet',
        'Likes, comments and order updates will show up here.',
        null,
      ),
      EmptyStateKind.orders: (
        'No orders yet',
        'Request an outfit from a designer to start your first order.',
        'Browse Designers',
      ),
      EmptyStateKind.measurements: (
        'No measurements yet',
        'You need a measurement session before you can request an outfit.',
        'Take Measurements',
      ),
      EmptyStateKind.comments: (
        'No comments yet',
        'Start the conversation.',
        null,
      ),
      EmptyStateKind.looks: ('No looks yet', 'Looks will appear here.', null),
      EmptyStateKind.profileReels: (
        'No Reels yet',
        'Reels this designer posts show up here.',
        null,
      ),
      EmptyStateKind.tagged: (
        'No tagged looks yet',
        'Looks designers tag you in show up here.',
        null,
      ),
      EmptyStateKind.reposts: (
        'No reposts yet',
        'Looks and Reels you repost show up here.',
        null,
      ),
      EmptyStateKind.privateAccount: (
        'This account is private',
        'Follow this designer to see their looks.',
        null,
      ),
      EmptyStateKind.orderThread: (
        'No messages yet',
        'Send the first message about this order.',
        null,
      ),
      EmptyStateKind.postUnavailable: (
        'This post is not available',
        'It may have been removed or made private.',
        'Back to Home',
      ),
      EmptyStateKind.profileUnavailable: (
        'This profile is not available',
        'It may have been removed or made private.',
        'Back',
      ),
      EmptyStateKind.adsNoCampaigns: (
        'No campaigns yet',
        'Boost a look to put it in front of more people.',
        'Boost a Look',
      ),
      EmptyStateKind.adsDesignerOnly: (
        'Ads are for designer accounts',
        'Become a designer to promote your looks to more people.',
        'Become a Designer',
      ),
      EmptyStateKind.adsMinor: (
        'Ads aren’t available for your account',
        'Ads are for accounts aged 18 and over.',
        null,
      ),
      EmptyStateKind.adsNoPosts: (
        'No posts to promote yet',
        'Post a look first, then promote it to reach more people.',
        'Create a Post',
      ),
      EmptyStateKind.adReceipts: (
        'No receipts yet',
        'A receipt shows here each time you pay for an ad.',
        null,
      ),
      EmptyStateKind.campaignNoResults: (
        'No results yet',
        'Results appear here once your ad starts running.',
        null,
      ),
      EmptyStateKind.orderUnavailable: (
        'You can’t view this order',
        'Only the buyer and the designer can see an order.',
        'Back to Orders',
      ),
      EmptyStateKind.liked: (
        'No liked looks yet',
        'Outfits you like will collect here.',
        null,
      ),
      EmptyStateKind.saved: (
        'No saved looks yet',
        'Save outfits you love and they’ll collect here.',
        null,
      ),
      EmptyStateKind.followers: (
        'No followers yet',
        'People who follow this account will show up here.',
        null,
      ),
      EmptyStateKind.following: (
        'Not following anyone yet',
        'Accounts this person follows will show up here.',
        null,
      ),
      EmptyStateKind.vault: (
        'No measurements yet',
        'Take your first scan and your measurements will show up here.',
        'Take Measurements',
      ),
      EmptyStateKind.earningsDesigner: (
        'Earnings are for designers',
        'Become a designer to start earning from your outfits.',
        'Become a Designer',
      ),
      EmptyStateKind.earningsLedger: (
        'No activity yet',
        'Payouts and escrow holds will show up here once you are '
            'commissioned.',
        null,
      ),
      EmptyStateKind.earningsLedgerUnpaid: (
        'No activity yet',
        'This account doesn’t take requests, so no payouts or escrow holds '
            'will show up here.',
        null,
      ),
      EmptyStateKind.yourBody: (
        'No 3D body yet',
        'Take your measurements to build one.',
        'Take Measurements',
      ),
      EmptyStateKind.tryOnBody: (
        'No 3D body yet',
        'Build your 3D body first, then try looks on it.',
        'Take Measurements',
      ),
    };

    for (final entry in copy.entries) {
    }

    testWidgets('a kind with a button draws none without a handler', (
      tester,
    ) async {
      await _pumpState(tester, const EmptyState(kind: EmptyStateKind.orders));
      expect(_button, findsNothing);
    });

    testWidgets('camera-permission carries the manual-entry escape hatch', (
      tester,
    ) async {
      var secondary = 0;
      await _pumpState(
        tester,
        EmptyState(
          kind: EmptyStateKind.cameraPermission,
          onCta: () {},
          onSecondaryCta: () => secondary++,
        ),
      );

      await tester.tap(find.text('Enter manually instead'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(secondary, 1);
    });

    testWidgets('overrides replace the kind copy', (tester) async {
      await _pumpState(
        tester,
        const EmptyState(
          kind: EmptyStateKind.looks,
          title: 'No saved looks yet',
          body: 'Save outfits you love.',
        ),
      );
      expect(find.text('No saved looks yet'), findsOneWidget);
      expect(find.text('No looks yet'), findsNothing);
    });
  });

  group('EmptyStateBody', () {

  });
}
