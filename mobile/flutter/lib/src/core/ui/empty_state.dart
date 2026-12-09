import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma home indicator zone under a screen: an empty state centres in
/// the body above it.
const double kHomeIndicatorZone = 40;

/// What an empty list says: the glyph, the title, the body and the one
/// optional action. Copy is the Figma `Empty State` instances' own; a kind
/// whose screen has no Figma frame keeps the same voice.
enum EmptyStateKind {
  followingFeed(
    AppIcons.users,
    'Follow designers to fill your feed',
    'Posts, Reels and looks from designers you follow show up here.',
    cta: 'Find Designers',
  ),
  forYouFeed(
    AppIcons.sparkles,
    'Your feed is warming up',
    'Explore looks and follow designers to shape what you see.',
    cta: 'Explore Looks',
  ),
  discover(
    AppIcons.search,
    'No results found',
    'Try a different word, or clear a filter.',
    cta: 'Clear Filters',
  ),
  notifications(
    AppIcons.bell,
    'No notifications yet',
    'Likes, comments and order updates will show up here.',
  ),
  orders(
    AppIcons.bag,
    'No orders yet',
    'Request an outfit from a designer to start your first order.',
    cta: 'Browse Designers',
  ),
  measurements(
    AppIcons.ruler,
    'No measurements yet',
    'You need a measurement session before you can request an outfit.',
    cta: 'Take Measurements',
  ),
  vault(
    AppIcons.ruler,
    'No measurements yet',
    'Take your first scan and your measurements will show up here.',
    cta: 'Take Measurements',
  ),
  comments(AppIcons.comment, 'No comments yet', 'Start the conversation.'),
  looks(AppIcons.play, 'No looks yet', 'Looks will appear here.'),
  profileReels(
    AppIcons.play,
    'No Reels yet',
    'Reels this designer posts show up here.',
  ),
  tagged(
    AppIcons.user,
    'No tagged looks yet',
    'Looks designers tag you in show up here.',
  ),
  reposts(
    AppIcons.repost,
    'No reposts yet',
    'Looks and Reels you repost show up here.',
  ),
  privateAccount(
    AppIcons.block,
    'This account is private',
    'Follow this designer to see their looks.',
  ),
  orderThread(
    AppIcons.comment,
    'No messages yet',
    'Send the first message about this order.',
  ),
  liked(
    AppIcons.heart,
    'No liked looks yet',
    'Outfits you like will collect here.',
  ),
  saved(
    AppIcons.bookmark,
    'No saved looks yet',
    'Save outfits you love and they’ll collect here.',
  ),
  followers(
    AppIcons.users,
    'No followers yet',
    'People who follow this account will show up here.',
  ),
  following(
    AppIcons.users,
    'Not following anyone yet',
    'Accounts this person follows will show up here.',
  ),
  earningsDesigner(
    AppIcons.wallet,
    'Earnings are for designers',
    'Become a designer to start earning from your outfits.',
    cta: 'Become a Designer',
  ),
  earningsLedger(
    AppIcons.wallet,
    'No activity yet',
    'Payouts and escrow holds will show up here once you are commissioned.',
  ),
  earningsLedgerUnpaid(
    AppIcons.wallet,
    'No activity yet',
    'This account doesn’t take requests, so no payouts or escrow holds will '
        'show up here.',
  ),
  yourBody(
    AppIcons.user,
    'No 3D body yet',
    'Take your measurements to build one.',
    cta: 'Take Measurements',
  ),
  tryOnBody(
    AppIcons.tryOn,
    'No 3D body yet',
    'Build your 3D body first, then try looks on it.',
    cta: 'Take Measurements',
  ),
  cameraPermission(
    AppIcons.camera,
    'Camera access is off',
    'Enable it in Settings to measure automatically.',
    cta: 'Open Settings',
    secondaryCta: 'Enter manually instead',
  ),
  postUnavailable(
    AppIcons.lock,
    'This post is not available',
    'It may have been removed or made private.',
    cta: 'Back to Home',
  ),
  profileUnavailable(
    AppIcons.lock,
    'This profile is not available',
    'It may have been removed or made private.',
    cta: 'Back',
  ),
  adsNoCampaigns(
    AppIcons.megaphone,
    'No campaigns yet',
    'Boost a look to put it in front of more people.',
    cta: 'Boost a Look',
  ),
  adsDesignerOnly(
    AppIcons.megaphone,
    'Ads are for designer accounts',
    'Become a designer to promote your looks to more people.',
    cta: 'Become a Designer',
  ),
  adsMinor(
    AppIcons.lock,
    'Ads aren’t available for your account',
    'Ads are for accounts aged 18 and over.',
  ),
  adsNoPosts(
    AppIcons.megaphone,
    'No posts to promote yet',
    'Post a look first, then promote it to reach more people.',
    cta: 'Create a Post',
  ),
  adReceipts(
    AppIcons.receipt,
    'No receipts yet',
    'A receipt shows here each time you pay for an ad.',
  ),
  campaignNoResults(
    AppIcons.megaphone,
    'No results yet',
    'Results appear here once your ad starts running.',
  ),
  orderUnavailable(
    AppIcons.lock,
    'You can’t view this order',
    'Only the buyer and the designer can see an order.',
    cta: 'Back to Orders',
  );

  const EmptyStateKind(
    this.icon,
    this.title,
    this.body, {
    this.cta,
    this.secondaryCta,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? cta;
  final String? secondaryCta;
}

/// EmptyState — the Figma `Empty State` instance for one [kind]: the shared
/// [StateMessage] with the kind's glyph and copy. The button shows only when
/// the kind has one and the screen gives it an [onCta]; a button that does
/// nothing is never drawn.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.kind,
    this.title,
    this.body,
    this.ctaLabel,
    this.onCta,
    this.onSecondaryCta,
    super.key,
  });

  final EmptyStateKind kind;

  /// Copy overrides for a screen that names its own words.
  final String? title;
  final String? body;
  final String? ctaLabel;

  final VoidCallback? onCta;
  final VoidCallback? onSecondaryCta;

  @override
  Widget build(BuildContext context) {
    return StateMessage(
      kind: StateMessageKind.empty,
      icon: kind.icon,
      title: title ?? kind.title,
      body: body ?? kind.body,
      actionLabel: ctaLabel ?? kind.cta,
      onAction: onCta,
      secondaryLabel: kind.secondaryCta,
      onSecondary: onSecondaryCta,
    );
  }
}

/// A screen's empty state centred in its body, scrolling when the text is
/// scaled past the space.
class EmptyStateBody extends StatelessWidget {
  const EmptyStateBody({
    required this.kind,
    this.title,
    this.body,
    this.ctaLabel,
    this.onCta,
    this.onSecondaryCta,
    this.padding = EdgeInsets.zero,
    this.aboveTabBar = false,
    super.key,
  });

  final EmptyStateKind kind;
  final String? title;
  final String? body;
  final String? ctaLabel;
  final VoidCallback? onCta;
  final VoidCallback? onSecondaryCta;

  /// Insets around the state, for a body that reserves room (a bottom bar).
  final EdgeInsets padding;

  /// The body is a tab screen: the state centres in the gap above the floating
  /// tab bar, not down to the screen's bottom edge.
  final bool aboveTabBar;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: aboveTabBar
            ? padding + EdgeInsets.only(bottom: tabBarClearance(context))
            : padding,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: EmptyState(
            kind: kind,
            title: title,
            body: body,
            ctaLabel: ctaLabel,
            onCta: onCta,
            onSecondaryCta: onSecondaryCta,
          ),
        ),
      ),
    );
  }
}

/// NotFoundState — the screen state of a profile, post or list that does not
/// exist (a 404): the [EmptyState] for an unavailable [kind] with one way
/// back, centred in the body. No retry, since asking again cannot find it.
class NotFoundState extends StatelessWidget {
  const NotFoundState({required this.kind, required this.onBack, super.key})
    : assert(
        kind == EmptyStateKind.postUnavailable ||
            kind == EmptyStateKind.profileUnavailable,
        'NotFoundState takes an unavailable kind',
      );

  final EmptyStateKind kind;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) =>
      EmptyStateBody(kind: kind, onCta: onBack);
}
