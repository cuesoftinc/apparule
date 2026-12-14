import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma home indicator zone under a screen: an empty state centres in
/// the body above it.
const double kHomeIndicatorZone = 40;

/// Whose list an empty profile list is: the signed-in person's own, or
/// someone else's. The kinds whose words differ ([EmptyStateKind.byOwner])
/// take one, so an own profile never reads "this designer".
enum EmptyStateOwner { self, other }

/// What an empty list says: the glyph, the title, the body and the one
/// optional action. Copy is the Figma `Empty State` instances' own; a kind
/// whose screen has no Figma frame keeps the same voice.
enum EmptyStateKind {
  followingFeed(AppIcons.users),

  /// The Following feed of a viewer who follows people who have not posted.
  followingFeedQuiet(AppIcons.users),
  forYouFeed(AppIcons.sparkles),
  discover(AppIcons.search),
  notifications(AppIcons.bell),
  orders(AppIcons.bag),
  measurements(AppIcons.ruler),
  vault(AppIcons.ruler),
  comments(AppIcons.comment),
  looks(AppIcons.tryOn),
  profileReels(AppIcons.play),
  tagged(AppIcons.user),
  reposts(AppIcons.repost),
  privateAccount(AppIcons.block),
  orderThread(AppIcons.comment),
  liked(AppIcons.heart),
  saved(AppIcons.bookmark),
  followers(AppIcons.users),
  following(AppIcons.users),
  earningsDesigner(AppIcons.wallet),
  earningsLedger(AppIcons.wallet),
  earningsLedgerUnpaid(AppIcons.wallet),
  yourBody(AppIcons.user),
  tryOnBody(AppIcons.tryOn),
  cameraPermission(AppIcons.camera),
  postUnavailable(AppIcons.lock),
  profileUnavailable(AppIcons.lock),
  adsNoCampaigns(AppIcons.megaphone),
  adsDesignerOnly(AppIcons.megaphone),
  adsMinor(AppIcons.lock),
  adsNoPosts(AppIcons.megaphone),
  adReceipts(AppIcons.receipt),
  campaignNoResults(AppIcons.megaphone),
  orderUnavailable(AppIcons.lock),
  orderNotFound(AppIcons.lock),
  clientNotFound(AppIcons.lock);

  const EmptyStateKind(this.icon);

  final IconData icon;

  /// The kinds that say one thing on the viewer's own profile and another on
  /// someone else's; [EmptyState] needs an [EmptyStateOwner] for them.
  bool get byOwner => switch (this) {
    EmptyStateKind.profileReels ||
    EmptyStateKind.tagged ||
    EmptyStateKind.reposts => true,
    _ => false,
  };

  String title(AppLocalizations l10n) => switch (this) {
    EmptyStateKind.followingFeed => l10n.uiAEmptyFollowingFeedTitle,
    EmptyStateKind.followingFeedQuiet => l10n.uiAEmptyFollowingFeedQuietTitle,
    EmptyStateKind.forYouFeed => l10n.uiAEmptyForYouFeedTitle,
    EmptyStateKind.discover => l10n.uiAEmptyDiscoverTitle,
    EmptyStateKind.notifications => l10n.uiAEmptyNotificationsTitle,
    EmptyStateKind.orders => l10n.uiAEmptyOrdersTitle,
    EmptyStateKind.measurements => l10n.uiAEmptyNoMeasurementsTitle,
    EmptyStateKind.vault => l10n.uiAEmptyNoMeasurementsTitle,
    EmptyStateKind.comments => l10n.uiAEmptyCommentsTitle,
    EmptyStateKind.looks => l10n.uiAEmptyLooksTitle,
    EmptyStateKind.profileReels => l10n.uiAEmptyProfileReelsTitle,
    EmptyStateKind.tagged => l10n.uiAEmptyTaggedTitle,
    EmptyStateKind.reposts => l10n.uiAEmptyRepostsTitle,
    EmptyStateKind.privateAccount => l10n.uiAEmptyPrivateAccountTitle,
    EmptyStateKind.orderThread => l10n.uiAEmptyOrderThreadTitle,
    EmptyStateKind.liked => l10n.uiAEmptyLikedTitle,
    EmptyStateKind.saved => l10n.uiAEmptySavedTitle,
    EmptyStateKind.followers => l10n.uiAEmptyFollowersTitle,
    EmptyStateKind.following => l10n.uiAEmptyFollowingTitle,
    EmptyStateKind.earningsDesigner => l10n.uiAEmptyEarningsDesignerTitle,
    EmptyStateKind.earningsLedger => l10n.uiAEmptyNoActivityTitle,
    EmptyStateKind.earningsLedgerUnpaid => l10n.uiAEmptyNoActivityTitle,
    EmptyStateKind.yourBody => l10n.uiAEmptyNo3dBodyTitle,
    EmptyStateKind.tryOnBody => l10n.uiAEmptyNo3dBodyTitle,
    EmptyStateKind.cameraPermission => l10n.uiAEmptyCameraPermissionTitle,
    EmptyStateKind.postUnavailable => l10n.uiAEmptyPostUnavailableTitle,
    EmptyStateKind.profileUnavailable => l10n.uiAEmptyProfileUnavailableTitle,
    EmptyStateKind.adsNoCampaigns => l10n.uiAEmptyAdsNoCampaignsTitle,
    EmptyStateKind.adsDesignerOnly => l10n.uiAEmptyAdsDesignerOnlyTitle,
    EmptyStateKind.adsMinor => l10n.uiAEmptyAdsMinorTitle,
    EmptyStateKind.adsNoPosts => l10n.uiAEmptyAdsNoPostsTitle,
    EmptyStateKind.adReceipts => l10n.uiAEmptyAdReceiptsTitle,
    EmptyStateKind.campaignNoResults => l10n.uiAEmptyCampaignNoResultsTitle,
    EmptyStateKind.orderUnavailable => l10n.uiAEmptyOrderUnavailableTitle,
    EmptyStateKind.orderNotFound => l10n.uiAEmptyOrderNotFoundTitle,
    EmptyStateKind.clientNotFound => l10n.uiAEmptyClientNotFoundTitle,
  };

  /// The body; a [byOwner] kind reads [owner] (own words while null).
  String body(AppLocalizations l10n, {EmptyStateOwner? owner}) {
    final other = owner == EmptyStateOwner.other;
    return switch (this) {
      EmptyStateKind.profileReels =>
        other
            ? l10n.uiAEmptyProfileReelsBody
            : l10n.uiAEmptyProfileReelsBodySelf,
      EmptyStateKind.tagged =>
        other ? l10n.profileTaggedEmptyOther : l10n.uiAEmptyTaggedBody,
      EmptyStateKind.reposts =>
        other ? l10n.profileRepostsEmptyOther : l10n.uiAEmptyRepostsBody,
      _ => _body(l10n),
    };
  }

  String _body(AppLocalizations l10n) => switch (this) {
    EmptyStateKind.followingFeed => l10n.uiAEmptyFollowingFeedBody,
    EmptyStateKind.followingFeedQuiet => l10n.uiAEmptyFollowingFeedQuietBody,
    EmptyStateKind.forYouFeed => l10n.uiAEmptyForYouFeedBody,
    EmptyStateKind.discover => l10n.uiAEmptyDiscoverBody,
    EmptyStateKind.notifications => l10n.uiAEmptyNotificationsBody,
    EmptyStateKind.orders => l10n.uiAEmptyOrdersBody,
    EmptyStateKind.measurements => l10n.uiAEmptyMeasurementsBody,
    EmptyStateKind.vault => l10n.uiAEmptyVaultBody,
    EmptyStateKind.comments => l10n.uiAEmptyCommentsBody,
    EmptyStateKind.looks => l10n.uiAEmptyLooksBody,
    EmptyStateKind.profileReels => l10n.uiAEmptyProfileReelsBodySelf,
    EmptyStateKind.tagged => l10n.uiAEmptyTaggedBody,
    EmptyStateKind.reposts => l10n.uiAEmptyRepostsBody,
    EmptyStateKind.privateAccount => l10n.uiAEmptyPrivateAccountBody,
    EmptyStateKind.orderThread => l10n.uiAEmptyOrderThreadBody,
    EmptyStateKind.liked => l10n.uiAEmptyLikedBody,
    EmptyStateKind.saved => l10n.uiAEmptySavedBody,
    EmptyStateKind.followers => l10n.uiAEmptyFollowersBody,
    EmptyStateKind.following => l10n.uiAEmptyFollowingBody,
    EmptyStateKind.earningsDesigner => l10n.uiAEmptyEarningsDesignerBody,
    EmptyStateKind.earningsLedger => l10n.uiAEmptyEarningsLedgerBody,
    EmptyStateKind.earningsLedgerUnpaid =>
      l10n.uiAEmptyEarningsLedgerUnpaidBody,
    EmptyStateKind.yourBody => l10n.uiAEmptyYourBodyBody,
    EmptyStateKind.tryOnBody => l10n.uiAEmptyTryOnBodyBody,
    EmptyStateKind.cameraPermission => l10n.uiAEmptyCameraPermissionBody,
    EmptyStateKind.postUnavailable => l10n.uiAEmptyUnavailableBody,
    EmptyStateKind.profileUnavailable => l10n.uiAEmptyUnavailableBody,
    EmptyStateKind.adsNoCampaigns => l10n.uiAEmptyAdsNoCampaignsBody,
    EmptyStateKind.adsDesignerOnly => l10n.uiAEmptyAdsDesignerOnlyBody,
    EmptyStateKind.adsMinor => l10n.uiAEmptyAdsMinorBody,
    EmptyStateKind.adsNoPosts => l10n.uiAEmptyAdsNoPostsBody,
    EmptyStateKind.adReceipts => l10n.uiAEmptyAdReceiptsBody,
    EmptyStateKind.campaignNoResults => l10n.uiAEmptyCampaignNoResultsBody,
    EmptyStateKind.orderUnavailable => l10n.uiAEmptyOrderUnavailableBody,
    EmptyStateKind.orderNotFound => l10n.uiAEmptyOrderNotFoundBody,
    EmptyStateKind.clientNotFound => l10n.uiAEmptyClientNotFoundBody,
  };

  String? cta(AppLocalizations l10n) => switch (this) {
    EmptyStateKind.followingFeed => l10n.uiAEmptyFindDesignersCta,
    EmptyStateKind.followingFeedQuiet => l10n.uiAEmptyFindDesignersCta,
    EmptyStateKind.forYouFeed => l10n.uiAEmptyExploreLooksCta,
    EmptyStateKind.discover => l10n.uiAEmptyClearFiltersCta,
    EmptyStateKind.orders => l10n.uiAEmptyBrowseDesignersCta,
    EmptyStateKind.measurements => l10n.uiAEmptyTakeMeasurementsCta,
    EmptyStateKind.vault => l10n.uiAEmptyTakeMeasurementsCta,
    EmptyStateKind.earningsDesigner => l10n.uiAEmptyBecomeDesignerCta,
    EmptyStateKind.yourBody => l10n.uiAEmptyTakeMeasurementsCta,
    EmptyStateKind.tryOnBody => l10n.uiAEmptyTakeMeasurementsCta,
    EmptyStateKind.cameraPermission => l10n.uiAEmptyOpenSettingsCta,
    EmptyStateKind.postUnavailable => l10n.uiAEmptyBackToHomeCta,
    EmptyStateKind.profileUnavailable => l10n.uiAEmptyBackToHomeCta,
    EmptyStateKind.adsNoCampaigns => l10n.uiAEmptyBoostALookCta,
    EmptyStateKind.adsDesignerOnly => l10n.uiAEmptyBecomeDesignerCta,
    EmptyStateKind.adsNoPosts => l10n.uiAEmptyCreateAPostCta,
    EmptyStateKind.orderUnavailable => l10n.uiAEmptyBackToOrdersCta,
    EmptyStateKind.orderNotFound => l10n.uiAEmptyBackToOrdersCta,
    EmptyStateKind.clientNotFound => l10n.uiAEmptyBackToClientsCta,
    _ => null,
  };

  String? secondaryCta(AppLocalizations l10n) => switch (this) {
    EmptyStateKind.cameraPermission => l10n.uiAEmptyEnterManuallyCta,
    _ => null,
  };
}

/// EmptyState — the Figma `Empty State` instance for one [kind]: the shared
/// [StateMessage] with the kind's glyph and copy. The button shows only when
/// the kind has one and the screen gives it an [onCta]; a button that does
/// nothing is never drawn.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.kind,
    this.owner,
    this.title,
    this.body,
    this.ctaLabel,
    this.onCta,
    this.onSecondaryCta,
    super.key,
  });

  final EmptyStateKind kind;

  /// Whose list it is; required by a [EmptyStateKind.byOwner] kind unless
  /// the screen names its own [body].
  final EmptyStateOwner? owner;

  /// Copy overrides for a screen that names its own words.
  final String? title;
  final String? body;
  final String? ctaLabel;

  final VoidCallback? onCta;
  final VoidCallback? onSecondaryCta;

  @override
  Widget build(BuildContext context) {
    assert(
      !kind.byOwner || owner != null || body != null,
      'EmptyState(${kind.name}) needs an owner: self or other', // l10n-ok
    );
    final l10n = context.l10n;
    return StateMessage(
      kind: StateMessageKind.empty,
      icon: kind.icon,
      title: title ?? kind.title(l10n),
      body: body ?? kind.body(l10n, owner: owner),
      actionLabel: ctaLabel ?? kind.cta(l10n),
      onAction: onCta,
      secondaryLabel: kind.secondaryCta(l10n),
      onSecondary: onSecondaryCta,
    );
  }
}

/// A screen's empty state centred in its body, scrolling when the text is
/// scaled past the space.
class EmptyStateBody extends StatelessWidget {
  const EmptyStateBody({
    required this.kind,
    this.owner,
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
  final EmptyStateOwner? owner;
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
            owner: owner,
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

/// NotFoundState — the screen state of a profile, post, order or list that
/// does not exist (a 404): the [EmptyState] for an unavailable [kind] with
/// one way back, centred in the body. No retry, since asking again cannot
/// find it.
class NotFoundState extends StatelessWidget {
  const NotFoundState({required this.kind, required this.onBack, super.key})
    : assert(
        kind == EmptyStateKind.postUnavailable ||
            kind == EmptyStateKind.profileUnavailable ||
            kind == EmptyStateKind.orderNotFound ||
            kind == EmptyStateKind.clientNotFound,
        'NotFoundState takes an unavailable kind', // l10n-ok
      );

  final EmptyStateKind kind;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) =>
      EmptyStateBody(kind: kind, onCta: onBack);
}
