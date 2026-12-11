import 'dart:async';

import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/ads/presentation/ad_add_budget_screen.dart';
import 'package:apparule/src/features/ads/presentation/ad_end_screen.dart';
import 'package:apparule/src/features/ads/presentation/ad_payment_screen.dart';
import 'package:apparule/src/features/ads/presentation/ad_receipts_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_campaign_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/ads/presentation/campaign_review_screen.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_code_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/clients/presentation/client_book_screen.dart';
import 'package:apparule/src/features/clients/presentation/client_screen.dart';
import 'package:apparule/src/features/clients/presentation/measurement_sharing_screen.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invite_inbox_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_invites_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_broadcast_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_summary_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/my_tickets_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/live_events/presentation/ticket_tiers_screen.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_state_page.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_split.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_screen.dart';
import 'package:apparule/src/features/models/presentation/bookings_screen.dart';
import 'package:apparule/src/features/models/presentation/model_editor_screen.dart';
import 'package:apparule/src/features/models/presentation/model_profile_screen.dart';
import 'package:apparule/src/features/models/presentation/models_screen.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_screen.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/orders/presentation/order_thread_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:apparule/src/features/press/presentation/event_press_screen.dart';
import 'package:apparule/src/features/press/presentation/press_kit_screen.dart';
import 'package:apparule/src/features/press/presentation/press_profile_screen.dart';
import 'package:apparule/src/features/press/presentation/press_replays_screen.dart';
import 'package:apparule/src/features/press/presentation/press_screen.dart';
import 'package:apparule/src/features/press/presentation/staff_verifications_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_screen.dart';
import 'package:apparule/src/features/profile/presentation/designer_studio_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/orders_badge_sync.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/roles_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:apparule/src/features/reels/presentation/reel_details_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_posting_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_record_screen.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/safety/presentation/under_review_screen.dart';
import 'package:apparule/src/features/sketch/presentation/sketch_studio_screen.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/buyer_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/inquiries_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/orders_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/sample_detail_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

part 'routes.g.dart';

// Typed route classes (go_router_builder, mobile-implementation.md §5).
// The tab shell carries the five branches; the feed/orders wave adds the
// §5 social+commerce routes (post/{id} + comments, request/{postId},
// orders/{id}) as full-screen top-level routes — their canvases render
// without the tab bar (C4/C5/C8-detail/C11).

/// The persistent tab shell (R6): Home, Discover, Measure, Reels, You (C43).
/// Notifications and Messages are routes inside the Home branch, opened from
/// the heart and the messages icon in Home's header; Orders, Settings and
/// the Designer Studio are routes inside the You branch.
@TypedStatefulShellRoute<AppShellRoute>(
  branches: <TypedStatefulShellBranch<StatefulShellBranchData>>[
    TypedStatefulShellBranch<HomeBranch>(
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<HomeRoute>(path: '/'),
        TypedGoRoute<NotificationsRoute>(path: '/notifications'),
        TypedGoRoute<MessagesRoute>(path: '/messages'),
      ],
    ),
    TypedStatefulShellBranch<DiscoverBranch>(
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<ExploreRoute>(path: '/discover'),
      ],
    ),
    TypedStatefulShellBranch<MeasureBranch>(
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<MeasureRoute>(path: '/measure'),
      ],
    ),
    TypedStatefulShellBranch<ReelsBranch>(
      routes: <TypedRoute<RouteData>>[TypedGoRoute<ReelsRoute>(path: '/reels')],
    ),
    TypedStatefulShellBranch<YouBranch>(
      routes: <TypedRoute<RouteData>>[
        TypedGoRoute<ProfileRoute>(path: '/profile'),
        TypedGoRoute<OrdersRoute>(path: '/orders'),
        TypedGoRoute<SettingsRoute>(path: '/settings'),
        TypedGoRoute<DesignerStudioRoute>(path: '/studio'),
      ],
    ),
  ],
)
class AppShellRoute extends StatefulShellRouteData {
  const AppShellRoute();

  @override
  Widget builder(
    BuildContext context,
    GoRouterState state,
    StatefulNavigationShell navigationShell,
  ) {
    return Consumer(
      builder: (context, ref, _) {
        final ordersBadge = ref.watch(ordersTabBadgeProvider).value ?? 0;
        // MI-16 (D22): the badge clears on an Orders visit, which now lives
        // inside the You branch: mark order kinds read post-frame.
        if (state.uri.path.startsWith('/orders') && ordersBadge > 0) {
          final sync = ref.read(ordersBadgeSyncProvider.notifier);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(sync.markVisited());
          });
        }
        final viewer = ref.watch(signedInViewerProvider).value;
        return AppShell(
          navigationShell: navigationShell,
          tabs: ref.watch(shellTabsProvider),
          youImage: seedMediaImageOrNull(viewer?.avatarUrl),
          youName: viewer?.displayName,
        );
      },
    );
  }
}

class HomeBranch extends StatefulShellBranchData {
  const HomeBranch();
}

class HomeRoute extends GoRouteData with $HomeRoute {
  const HomeRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) => const HomeScreen();
}

class ReelsBranch extends StatefulShellBranchData {
  const ReelsBranch();
}

class ReelsRoute extends GoRouteData with $ReelsRoute {
  const ReelsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.reels,
        surface: CapabilitySurface.tab,
        child: ReelsScreen(),
      );
}

class MessagesRoute extends GoRouteData with $MessagesRoute {
  const MessagesRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MessagesScreen();
}

class DiscoverBranch extends StatefulShellBranchData {
  const DiscoverBranch();
}

class MeasureBranch extends StatefulShellBranchData {
  const MeasureBranch();
}

/// The Measure tab (R6, R13): the centre of the bar.
class MeasureRoute extends GoRouteData with $MeasureRoute {
  const MeasureRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MeasureTabScreen();
}

/// Discover (the old Explore). The class keeps its name for its callers.
class ExploreRoute extends GoRouteData with $ExploreRoute {
  const ExploreRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ExploreScreen();
}

/// The old `/explore` path, kept so a saved link still lands on Discover.
@TypedGoRoute<LegacyExploreRoute>(path: '/explore')
class LegacyExploreRoute extends GoRouteData with $LegacyExploreRoute {
  const LegacyExploreRoute();

  @override
  String? redirect(BuildContext context, GoRouterState state) =>
      const ExploreRoute().location;
}

class YouBranch extends StatefulShellBranchData {
  const YouBranch();
}

class OrdersRoute extends GoRouteData with $OrdersRoute {
  const OrdersRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OrdersScreen();
}

/// The Designer Studio, a page of the You tab for designers (R15).
class DesignerStudioRoute extends GoRouteData with $DesignerStudioRoute {
  const DesignerStudioRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const DesignerStudioScreen();
}

class ProfileRoute extends GoRouteData with $ProfileRoute {
  const ProfileRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ProfileScreen();
}

/// C1 — outside the shell: the auth redirect (stubbed this wave) sends
/// signed-out users here once the auth wave lands.
@TypedGoRoute<SignInRoute>(path: '/signin')
class SignInRoute extends GoRouteData with $SignInRoute {
  const SignInRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SignInScreen();
}

/// C1 step 1 — the emailed-code address, pushed from the Welcome screen.
@TypedGoRoute<EmailRequestRoute>(path: '/signin/email')
class EmailRequestRoute extends GoRouteData with $EmailRequestRoute {
  const EmailRequestRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EmailRequestScreen();
}

/// C1 step 2 — the six-digit code, pushed from the address step.
@TypedGoRoute<EmailCodeRoute>(path: '/signin/code')
class EmailCodeRoute extends GoRouteData with $EmailCodeRoute {
  const EmailCodeRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EmailCodeScreen();
}

/// The age step: a FIRST sign-in redirects here before the C1b interstitial
/// (13 or older, a parent's consent under 18).
@TypedGoRoute<AgeConsentRoute>(path: '/onboarding/age')
class AgeConsentRoute extends GoRouteData with $AgeConsentRoute {
  const AgeConsentRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AgeConsentScreen();
}

/// C36 — the first-run onboarding: five swipeable pages that explain the
/// app. The router sends a signed-out first launch here and leaves the
/// route open to everyone else, so it can be replayed.
@TypedGoRoute<OnboardingRoute>(path: '/welcome')
class OnboardingRoute extends GoRouteData with $OnboardingRoute {
  const OnboardingRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OnboardingScreen();
}

/// C6 — deep-linkable capture flow, full-screen outside the tab shell
/// (mobile-implementation.md §10). The guide and the MI-13 manual
/// fallback are SIBLING routes under the `/capture` prefix, not nested
/// children — nesting would stack a live CaptureScreen (camera and all)
/// beneath them on every deep link.
///
/// Capture stores two photos through the upload gate, so it is gated on
/// `uploads_images` like the other screens that upload; tape entry stays
/// reachable from its quiet state.
@TypedGoRoute<CaptureRoute>(path: '/capture')
class CaptureRoute extends GoRouteData with $CaptureRoute {
  const CaptureRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.uploadsImages,
    create: true,
    // The capture family's shell (C84 on the iPad), as its other states.
    fallback: CaptureStateScreen(
      page: CaptureStatePage.problem(
        context,
        problem: CaptureProblem.uploadsOff,
        onEnterManually: () =>
            const ManualEntryRoute().pushReplacement(context),
        onBack: () =>
            context.canPop() ? context.pop() : const HomeRoute().go(context),
      ),
    ),
    child: const CaptureScreen(),
  );
}

/// C6's instructional guide — the first-run ➕ entry (§10).
@TypedGoRoute<CaptureGuideRoute>(path: '/capture/guide')
class CaptureGuideRoute extends GoRouteData with $CaptureGuideRoute {
  const CaptureGuideRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CaptureGuideScreen();
}

/// MI-13 manual entry — the fallback for QC that never clears or a
/// denied camera (flows/vault.md §1/§2).
@TypedGoRoute<ManualEntryRoute>(path: '/capture/manual')
class ManualEntryRoute extends GoRouteData with $ManualEntryRoute {
  const ManualEntryRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ManualEntryScreen();
}

/// C7 — reached from the Profile tab header ring (pages.md Part C).
@TypedGoRoute<VaultRoute>(path: '/vault')
class VaultRoute extends GoRouteData with $VaultRoute {
  const VaultRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const VaultScreen();
}

/// C14 — payout push notifications deep-link here (pages.md Part C).
@TypedGoRoute<EarningsRoute>(path: '/earnings')
class EarningsRoute extends GoRouteData with $EarningsRoute {
  const EarningsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EarningsScreen();
}

/// The tailor's client book, opened from the Designer Studio (R21).
@TypedGoRoute<ClientBookRoute>(
  path: '/studio/clients',
  routes: <TypedRoute<RouteData>>[TypedGoRoute<ClientRoute>(path: ':id')],
)
class ClientBookRoute extends GoRouteData with $ClientBookRoute {
  const ClientBookRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ClientBookScreen();
}

/// One client of the book, with their measurements, history and orders.
class ClientRoute extends GoRouteData with $ClientRoute {
  const ClientRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ClientScreen(clientId: id);
}

/// Measurement Sharing, a client's consent to the designers that read their
/// measurements (R5).
@TypedGoRoute<MeasurementSharingRoute>(path: '/settings/measurement-sharing')
class MeasurementSharingRoute extends GoRouteData
    with $MeasurementSharingRoute {
  const MeasurementSharingRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MeasurementSharingScreen();
}

/// C4 — post detail, full-screen over the shell; the app-link target for
/// `apparule.cuesoft.io/p/{post_id}` permalinks (§5). C11's comments
/// route nests beneath so a comments deep link stacks the post under it.
@TypedGoRoute<PostDetailRoute>(
  path: '/post/:id',
  routes: <TypedRoute<RouteData>>[
    TypedGoRoute<PostCommentsRoute>(path: 'comments'),
  ],
)
class PostDetailRoute extends GoRouteData with $PostDetailRoute {
  const PostDetailRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PostDetailScreen(postId: id);
}

/// C11 — the full-height comments sheet over the dimmed post (pages.md
/// [Specified 2026-07-18]): a transparent page, so C4 stays visible
/// beneath the scrim.
class PostCommentsRoute extends GoRouteData with $PostCommentsRoute {
  const PostCommentsRoute({required this.id});

  final String id;

  @override
  Page<void> buildPage(BuildContext context, GoRouterState state) {
    return CustomTransitionPage<void>(
      key: state.pageKey,
      opaque: false,
      barrierColor: kModalDim,
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          SlideTransition(
            position: animation.drive(
              Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero),
            ),
            child: child,
          ),
      child: CommentsScreen(postId: id),
    );
  }
}

/// C15 — the designer post composer (M-11; §5 route map `/create/post`),
/// full-screen over the shell. The M-11 chooser's "Post an outfit" pushes
/// designers here; non-designers route to C13 become-a-designer — the
/// gate lives at the chooser (the fake post repository cannot see the
/// earnings side's session-enabled flag, so it never re-gates).
@TypedGoRoute<ComposerRoute>(path: '/create/post')
class ComposerRoute extends GoRouteData with $ComposerRoute {
  const ComposerRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.uploadsImages,
        create: true,
        child: ComposerScreen(),
      );
}

/// C5 — the request stepper (MI-10), reached from a post's Request CTA,
/// never a blank compose surface (§5 ➕ note).
@TypedGoRoute<RequestRoute>(path: '/request/:postId')
class RequestRoute extends GoRouteData with $RequestRoute {
  const RequestRoute({required this.postId, this.fabricId, this.colourId});

  final String postId;

  /// The fabric and colour chosen in Try On (the designer's ids or the
  /// app's preset ids); the request carries them.
  final String? fabricId;
  final String? colourId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      RequestStepperScreen(
        postId: postId,
        fabricId: fabricId,
        colourId: colourId,
      );
}

/// Try On: the shopper's 3D body wearing the post's 3D garment.
@TypedGoRoute<TryOnRoute>(path: '/try-on/:postId')
class TryOnRoute extends GoRouteData with $TryOnRoute {
  const TryOnRoute({required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      TryOnScreen(postId: postId);
}

/// Designer tools: draw or upload a sketch to be made into a 3D garment.
@TypedGoRoute<SketchStudioRoute>(path: '/designer/sketch')
class SketchStudioRoute extends GoRouteData with $SketchStudioRoute {
  const SketchStudioRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.uploadsImages,
        create: true,
        child: SketchStudioScreen(),
      );
}

/// C8 detail — push notifications deep-link here (pages.md C8).
@TypedGoRoute<OrderDetailRoute>(path: '/orders/:id')
class OrderDetailRoute extends GoRouteData with $OrderDetailRoute {
  const OrderDetailRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      OrderDetailScreen(orderId: id);
}

/// C10 — the activity sheet (profile feature, §3: its entry points are
/// the C2 top-bar bell and the profile tab's bell affordance).
class NotificationsRoute extends GoRouteData with $NotificationsRoute {
  const NotificationsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const NotificationsScreen();
}

/// C9 — edit profile. Declared BEFORE the `/profile/:username` param
/// route: go_router walks routes in declaration order, so the literal
/// segment must win over `username: "edit"`.
@TypedGoRoute<EditProfileRoute>(path: '/profile/edit')
class EditProfileRoute extends GoRouteData with $EditProfileRoute {
  const EditProfileRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EditProfileScreen();
}

/// C9 — another user's profile (pages.md: others = B6). C12's
/// followers/following lists nest beneath, so a list deep link stacks
/// the profile under it.
@TypedGoRoute<PublicProfileRoute>(
  path: '/profile/:username',
  routes: <TypedRoute<RouteData>>[
    TypedGoRoute<FollowersRoute>(path: 'followers'),
    TypedGoRoute<FollowingRoute>(path: 'following'),
  ],
)
class PublicProfileRoute extends GoRouteData with $PublicProfileRoute {
  const PublicProfileRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PublicProfileScreen(username: username);
}

/// C12 — followers tab ([Specified 2026-07-18]: = B6 lists).
class FollowersRoute extends GoRouteData with $FollowersRoute {
  const FollowersRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) => FollowListScreen(
    username: username,
    initialKind: FollowListKind.followers,
  );
}

/// C12 — following tab.
class FollowingRoute extends GoRouteData with $FollowingRoute {
  const FollowingRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) => FollowListScreen(
    username: username,
    initialKind: FollowListKind.following,
  );
}

/// B7 — settings (C9's gear): a route of the You branch, its Figma frames
/// carry the tab bar. The sub-screens are full-screen siblings (their frames
/// carry the home indicator), so they draw over the tab bar.
class SettingsRoute extends GoRouteData with $SettingsRoute {
  const SettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsScreen();
}

/// B7 sub-screen — per-event notification toggles.
@TypedGoRoute<NotificationSettingsRoute>(path: '/settings/notifications')
class NotificationSettingsRoute extends GoRouteData
    with $NotificationSettingsRoute {
  const NotificationSettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.notifications);
}

/// B7 sub-screen — privacy & consent.
@TypedGoRoute<PrivacySettingsRoute>(path: '/settings/privacy')
class PrivacySettingsRoute extends GoRouteData with $PrivacySettingsRoute {
  const PrivacySettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.privacy);
}

/// B7 sub-screen of Privacy and Consent — Blocked Accounts with Unblock.
@TypedGoRoute<BlockedAccountsRoute>(path: '/settings/privacy/blocked')
class BlockedAccountsRoute extends GoRouteData with $BlockedAccountsRoute {
  const BlockedAccountsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.blockedAccounts);
}

/// B7 sub-screen — account & data (the danger ladder lives here).
@TypedGoRoute<AccountDataRoute>(path: '/settings/account')
class AccountDataRoute extends GoRouteData with $AccountDataRoute {
  const AccountDataRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.accountData);
}

/// B7 sub-screen — appearance: theme, language and measurement set.
@TypedGoRoute<AppearanceRoute>(path: '/settings/appearance')
class AppearanceRoute extends GoRouteData with $AppearanceRoute {
  const AppearanceRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.appearance);
}

/// B7 sub-screen — Body: the body the 3D models show (R118).
@TypedGoRoute<BodySettingsRoute>(path: '/settings/body')
class BodySettingsRoute extends GoRouteData with $BodySettingsRoute {
  const BodySettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.body);
}

/// The optional step after the age step: which body the 3D models show
/// (R118). Leaves for the feed.
@TypedGoRoute<BodyChoiceRoute>(path: '/onboarding/body')
class BodyChoiceRoute extends GoRouteData with $BodyChoiceRoute {
  const BodyChoiceRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BodyChoiceScreen();
}

/// B7 sub-screen — Parent Approval: a 13 to 17 account's approval, once a
/// parent or guardian approved it (a held account gets [ParentHoldRoute]).
@TypedGoRoute<ParentApprovalRoute>(path: '/settings/parent-approval')
class ParentApprovalRoute extends GoRouteData with $ParentApprovalRoute {
  const ParentApprovalRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.parentApproval);
}

/// The only screen of a held account (13 to 17, no parent's approval yet):
/// Parent Approval on its own, with Help, Log Out and Delete Account. The
/// router sends a held account here from every other route.
@TypedGoRoute<ParentHoldRoute>(path: '/parent-approval')
class ParentHoldRoute extends GoRouteData with $ParentHoldRoute {
  const ParentHoldRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ParentConsentScreen(held: true);
}

/// B7 sub-screen — help and support: the guide and the legal pages.
@TypedGoRoute<HelpSupportRoute>(path: '/settings/help')
class HelpSupportRoute extends GoRouteData with $HelpSupportRoute {
  const HelpSupportRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const SettingsEntry(page: SettingsPage.help);
}

/// C13 — designer onboarding intro (§5 route map).
@TypedGoRoute<DesignerOnboardingRoute>(path: '/designer/onboarding')
class DesignerOnboardingRoute extends GoRouteData
    with $DesignerOnboardingRoute {
  const DesignerOnboardingRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const DesignerOnboardingScreen();
}

/// C13 — the payout banking form. A SIBLING under the prefix, not a
/// child (the capture-guide precedent): nesting would stack a stale
/// intro beneath every re-verification entry (C8 banner, C14 chip).
@TypedGoRoute<PayoutAccountRoute>(path: '/designer/onboarding/payout')
class PayoutAccountRoute extends GoRouteData with $PayoutAccountRoute {
  const PayoutAccountRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const PayoutAccountScreen();
}

// Pre-declared social routes: each builds the placeholder screen of its
// area, which the owning area replaces inside that screen file. The paths
// with a fixed word come before the `:id` ones so they match first.

/// Message routes (outside the shell: the chat draws no tab bar).
@TypedGoRoute<NewMessageRoute>(path: '/messages/new')
class NewMessageRoute extends GoRouteData with $NewMessageRoute {
  const NewMessageRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const NewMessageScreen();
}

@TypedGoRoute<OrderThreadRoute>(path: '/messages/order/:orderId')
class OrderThreadRoute extends GoRouteData with $OrderThreadRoute {
  const OrderThreadRoute({required this.orderId});

  final String orderId;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      OrderThreadScreen(orderId: orderId);
}

@TypedGoRoute<ChatRoute>(path: '/messages/:id')
class ChatRoute extends GoRouteData with $ChatRoute {
  const ChatRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => ChatEntry(id: id);
}

/// Story routes.
@TypedGoRoute<OwnStoryRoute>(path: '/stories/own')
class OwnStoryRoute extends GoRouteData with $OwnStoryRoute {
  const OwnStoryRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const OwnStoryScreen();
}

@TypedGoRoute<StoryViewerRoute>(path: '/stories/:username')
class StoryViewerRoute extends GoRouteData with $StoryViewerRoute {
  const StoryViewerRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      StoryViewerScreen(username: username);
}

@TypedGoRoute<StoryCreatorRoute>(path: '/create/story')
class StoryCreatorRoute extends GoRouteData with $StoryCreatorRoute {
  const StoryCreatorRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.uploadsImages,
        create: true,
        child: StoryCreatorScreen(),
      );
}

/// Reel creation routes.
@TypedGoRoute<ReelRecordRoute>(
  path: '/create/reel',
  routes: <TypedRoute<RouteData>>[
    TypedGoRoute<ReelDetailsRoute>(path: 'details'),
    TypedGoRoute<ReelPostingRoute>(path: 'posting'),
  ],
)
class ReelRecordRoute extends GoRouteData with $ReelRecordRoute {
  const ReelRecordRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.reels,
        create: true,
        child: ReelRecordScreen(),
      );
}

class ReelDetailsRoute extends GoRouteData with $ReelDetailsRoute {
  const ReelDetailsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.reels,
        create: true,
        child: ReelDetailsScreen(),
      );
}

class ReelPostingRoute extends GoRouteData with $ReelPostingRoute {
  const ReelPostingRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.reels,
        create: true,
        child: ReelPostingScreen(),
      );
}

/// Live, event and fashion week routes.
@TypedGoRoute<RunwaysRoute>(path: '/runways')
class RunwaysRoute extends GoRouteData with $RunwaysRoute {
  const RunwaysRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const RunwaysScreen();
}

@TypedGoRoute<GoLiveRoute>(path: '/live/go')
class GoLiveRoute extends GoRouteData with $GoLiveRoute {
  const GoLiveRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.live,
        create: true,
        child: GoLiveScreen(),
      );
}

@TypedGoRoute<GoLiveBroadcastRoute>(path: '/live/go/broadcast/:id')
class GoLiveBroadcastRoute extends GoRouteData with $GoLiveBroadcastRoute {
  const GoLiveBroadcastRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.live,
    create: true,
    child: GoLiveBroadcastScreen(id: id),
  );
}

@TypedGoRoute<GoLiveSummaryRoute>(path: '/live/go/summary/:id')
class GoLiveSummaryRoute extends GoRouteData with $GoLiveSummaryRoute {
  const GoLiveSummaryRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      GoLiveSummaryScreen(id: id);
}

@TypedGoRoute<LiveViewerRoute>(path: '/live/:id')
class LiveViewerRoute extends GoRouteData with $LiveViewerRoute {
  const LiveViewerRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.live,
    child: LiveViewerScreen(id: id),
  );
}

@TypedGoRoute<EventsRoute>(path: '/events')
class EventsRoute extends GoRouteData with $EventsRoute {
  const EventsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) => const EventsHub();
}

@TypedGoRoute<EventCreateRoute>(path: '/events/new')
class EventCreateRoute extends GoRouteData with $EventCreateRoute {
  const EventCreateRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EventCreateScreen();
}

@TypedGoRoute<MyEventsRoute>(path: '/events/mine')
class MyEventsRoute extends GoRouteData with $MyEventsRoute {
  const MyEventsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MyEventsScreen();
}

@TypedGoRoute<EventEditRoute>(path: '/events/:id/edit')
class EventEditRoute extends GoRouteData with $EventEditRoute {
  const EventEditRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      EventCreateScreen(editId: id);
}

@TypedGoRoute<EventTicketsRoute>(path: '/events/:id/tickets')
class EventTicketsRoute extends GoRouteData with $EventTicketsRoute {
  const EventTicketsRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      TicketTiersScreen(eventId: id);
}

@TypedGoRoute<EventInvitesRoute>(path: '/events/:id/invites')
class EventInvitesRoute extends GoRouteData with $EventInvitesRoute {
  const EventInvitesRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      EventInvitesScreen(eventId: id);
}

@TypedGoRoute<TicketsRoute>(path: '/tickets')
class TicketsRoute extends GoRouteData with $TicketsRoute {
  const TicketsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const MyTicketsScreen();
}

@TypedGoRoute<EventInviteInboxRoute>(path: '/event-invites')
class EventInviteInboxRoute extends GoRouteData with $EventInviteInboxRoute {
  const EventInviteInboxRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const EventInviteInboxScreen();
}

@TypedGoRoute<EventRoute>(path: '/events/:id')
class EventRoute extends GoRouteData with $EventRoute {
  const EventRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      EventsHub(openId: id);
}

@TypedGoRoute<UnderReviewRoute>(path: '/under-review/:id')
class UnderReviewRoute extends GoRouteData with $UnderReviewRoute {
  const UnderReviewRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      UnderReviewScreen(id: id);
}

@TypedGoRoute<EventAttendeesRoute>(path: '/events/:id/attendees')
class EventAttendeesRoute extends GoRouteData with $EventAttendeesRoute {
  const EventAttendeesRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      EventAttendeesScreen(id: id);
}

@TypedGoRoute<FashionWeeksRoute>(path: '/fashion-weeks')
class FashionWeeksRoute extends GoRouteData with $FashionWeeksRoute {
  const FashionWeeksRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const FashionWeeksHub();
}

@TypedGoRoute<FashionWeekRoute>(path: '/fashion-weeks/:id')
class FashionWeekRoute extends GoRouteData with $FashionWeekRoute {
  const FashionWeekRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      FashionWeeksHub(openId: id);
}

/// Ads Manager routes.
@TypedGoRoute<AdsManagerRoute>(path: '/ads')
class AdsManagerRoute extends GoRouteData with $AdsManagerRoute {
  const AdsManagerRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const AdsManagerScreen();
}

@TypedGoRoute<AdsCreateRoute>(path: '/ads/new')
class AdsCreateRoute extends GoRouteData with $AdsCreateRoute {
  const AdsCreateRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.adsMedia,
        create: true,
        child: CapabilityGate(
          capability: Capability.buyPromotion,
          create: true,
          child: AdsCreateScreen(),
        ),
      );
}

@TypedGoRoute<AdReceiptsRoute>(path: '/ads/receipts')
class AdReceiptsRoute extends GoRouteData with $AdReceiptsRoute {
  const AdReceiptsRoute();

  // A store build shows a campaign's status and results only.
  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const CapabilityGate(
        capability: Capability.buyPromotion,
        child: AdReceiptsScreen(),
      );
}

@TypedGoRoute<AdsCampaignRoute>(path: '/ads/:id')
class AdsCampaignRoute extends GoRouteData with $AdsCampaignRoute {
  const AdsCampaignRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      AdsCampaignScreen(id: id);
}

@TypedGoRoute<CampaignReviewRoute>(path: '/ads/:id/review')
class CampaignReviewRoute extends GoRouteData with $CampaignReviewRoute {
  const CampaignReviewRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      CampaignReviewScreen(id: id);
}

@TypedGoRoute<AdEditRoute>(path: '/ads/:id/edit')
class AdEditRoute extends GoRouteData with $AdEditRoute {
  const AdEditRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.adsMedia,
    create: true,
    child: CapabilityGate(
      capability: Capability.buyPromotion,
      create: true,
      child: AdsCreateScreen(editId: id),
    ),
  );
}

@TypedGoRoute<AdPaymentRoute>(path: '/ads/:id/pay')
class AdPaymentRoute extends GoRouteData with $AdPaymentRoute {
  const AdPaymentRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.buyPromotion,
    child: AdPaymentScreen(id: id),
  );
}

@TypedGoRoute<AdEndRoute>(path: '/ads/:id/end')
class AdEndRoute extends GoRouteData with $AdEndRoute {
  const AdEndRoute({required this.id});

  final String id;

  // A store build shows a campaign's status and results only.
  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.buyPromotion,
    child: AdEndScreen(id: id),
  );
}

@TypedGoRoute<AdAddBudgetRoute>(path: '/ads/:id/add-budget')
class AdAddBudgetRoute extends GoRouteData with $AdAddBudgetRoute {
  const AdAddBudgetRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) => CapabilityGate(
    capability: Capability.buyPromotion,
    child: AdAddBudgetScreen(id: id),
  );
}

@TypedGoRoute<RolesSettingsRoute>(path: '/settings/roles')
class RolesSettingsRoute extends GoRouteData with $RolesSettingsRoute {
  const RolesSettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const RolesScreen();
}

@TypedGoRoute<PressRoute>(path: '/press')
class PressRoute extends GoRouteData with $PressRoute {
  const PressRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const PressScreen();
}

@TypedGoRoute<PressReplaysRoute>(path: '/press/replays')
class PressReplaysRoute extends GoRouteData with $PressReplaysRoute {
  const PressReplaysRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const PressReplaysScreen();
}

@TypedGoRoute<PressProfileRoute>(path: '/press-profile/:username')
class PressProfileRoute extends GoRouteData with $PressProfileRoute {
  const PressProfileRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PressProfileScreen(username: username);
}

@TypedGoRoute<StaffVerificationsRoute>(path: '/staff/verifications')
class StaffVerificationsRoute extends GoRouteData
    with $StaffVerificationsRoute {
  const StaffVerificationsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const StaffVerificationsScreen();
}

@TypedGoRoute<DesignerPressKitRoute>(path: '/press-kit/designer/:username')
class DesignerPressKitRoute extends GoRouteData with $DesignerPressKitRoute {
  const DesignerPressKitRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PressKitScreen.designer(username: username);
}

@TypedGoRoute<EventPressKitRoute>(path: '/events/:id/press-kit')
class EventPressKitRoute extends GoRouteData with $EventPressKitRoute {
  const EventPressKitRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      PressKitScreen.event(id: id);
}

@TypedGoRoute<EventPressRoute>(path: '/events/:id/press')
class EventPressRoute extends GoRouteData with $EventPressRoute {
  const EventPressRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      EventPressScreen(eventId: id);
}

@TypedGoRoute<BuyerRoute>(path: '/buyer')
class BuyerRoute extends GoRouteData with $BuyerRoute {
  const BuyerRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BuyerScreen();
}

@TypedGoRoute<WholesaleOrdersRoute>(path: '/wholesale/orders')
class WholesaleOrdersRoute extends GoRouteData with $WholesaleOrdersRoute {
  const WholesaleOrdersRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const WholesaleOrdersScreen();
}

@TypedGoRoute<WholesaleOrderRoute>(path: '/wholesale/orders/:id')
class WholesaleOrderRoute extends GoRouteData with $WholesaleOrderRoute {
  const WholesaleOrderRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      WholesaleOrderScreen(id: id);
}

@TypedGoRoute<SampleRequestRoute>(path: '/wholesale/samples/:id')
class SampleRequestRoute extends GoRouteData with $SampleRequestRoute {
  const SampleRequestRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      SampleRequestScreen(id: id);
}

@TypedGoRoute<InquiriesRoute>(path: '/wholesale/inquiries')
class InquiriesRoute extends GoRouteData with $InquiriesRoute {
  const InquiriesRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const InquiriesScreen();
}

@TypedGoRoute<InquiryRoute>(path: '/wholesale/inquiries/:id')
class InquiryRoute extends GoRouteData with $InquiryRoute {
  const InquiryRoute({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      InquiryScreen(id: id);
}

@TypedGoRoute<WholesaleSettingsRoute>(path: '/wholesale/settings')
class WholesaleSettingsRoute extends GoRouteData with $WholesaleSettingsRoute {
  const WholesaleSettingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const WholesaleSettingsScreen();
}

@TypedGoRoute<WholesaleRoute>(path: '/wholesale/:username')
class WholesaleRoute extends GoRouteData with $WholesaleRoute {
  const WholesaleRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      WholesaleScreen(username: username);
}

@TypedGoRoute<ModelsRoute>(path: '/models')
class ModelsRoute extends GoRouteData with $ModelsRoute {
  const ModelsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ModelsScreen();
}

@TypedGoRoute<ModelEditRoute>(path: '/models/edit')
class ModelEditRoute extends GoRouteData with $ModelEditRoute {
  const ModelEditRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const ModelEditorScreen();
}

@TypedGoRoute<ModelRoute>(path: '/models/:username')
class ModelRoute extends GoRouteData with $ModelRoute {
  const ModelRoute({required this.username});

  final String username;

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      ModelProfileScreen(username: username);
}

@TypedGoRoute<BookingsRoute>(path: '/bookings')
class BookingsRoute extends GoRouteData with $BookingsRoute {
  const BookingsRoute();

  @override
  Widget build(BuildContext context, GoRouterState state) =>
      const BookingsScreen();
}
