// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'routes.dart';

// **************************************************************************
// GoRouterGenerator
// **************************************************************************

List<RouteBase> get $appRoutes => [
  $appShellRoute,
  $legacyExploreRoute,
  $signInRoute,
  $emailRequestRoute,
  $emailCodeRoute,
  $ageConsentRoute,
  $onboardingRoute,
  $captureRoute,
  $captureGuideRoute,
  $manualEntryRoute,
  $vaultRoute,
  $earningsRoute,
  $clientBookRoute,
  $measurementSharingRoute,
  $postDetailRoute,
  $composerRoute,
  $requestRoute,
  $tryOnRoute,
  $sketchStudioRoute,
  $orderDetailRoute,
  $editProfileRoute,
  $publicProfileRoute,
  $notificationSettingsRoute,
  $privacySettingsRoute,
  $blockedAccountsRoute,
  $accountDataRoute,
  $appearanceRoute,
  $bodySettingsRoute,
  $bodyChoiceRoute,
  $parentApprovalRoute,
  $parentHoldRoute,
  $helpSupportRoute,
  $designerOnboardingRoute,
  $payoutAccountRoute,
  $newMessageRoute,
  $orderThreadRoute,
  $chatRoute,
  $ownStoryRoute,
  $storyViewerRoute,
  $storyCreatorRoute,
  $reelRecordRoute,
  $runwaysRoute,
  $goLiveRoute,
  $goLiveBroadcastRoute,
  $goLiveSummaryRoute,
  $liveViewerRoute,
  $eventsRoute,
  $eventCreateRoute,
  $myEventsRoute,
  $eventEditRoute,
  $eventTicketsRoute,
  $eventInvitesRoute,
  $ticketsRoute,
  $eventInviteInboxRoute,
  $eventRoute,
  $underReviewRoute,
  $eventAttendeesRoute,
  $fashionWeeksRoute,
  $fashionWeekRoute,
  $adsManagerRoute,
  $adsCreateRoute,
  $adReceiptsRoute,
  $adsCampaignRoute,
  $campaignReviewRoute,
  $adEditRoute,
  $adPaymentRoute,
  $adEndRoute,
  $adAddBudgetRoute,
  $rolesSettingsRoute,
  $pressRoute,
  $pressReplaysRoute,
  $pressProfileRoute,
  $staffVerificationsRoute,
  $designerPressKitRoute,
  $eventPressKitRoute,
  $eventPressRoute,
  $buyerRoute,
  $wholesaleOrdersRoute,
  $wholesaleOrderRoute,
  $sampleRequestRoute,
  $inquiriesRoute,
  $inquiryRoute,
  $wholesaleSettingsRoute,
  $wholesaleRoute,
  $modelsRoute,
  $modelEditRoute,
  $modelRoute,
  $bookingsRoute,
];

RouteBase get $appShellRoute => StatefulShellRouteData.$route(
  factory: $AppShellRouteExtension._fromState,
  branches: [
    StatefulShellBranchData.$branch(
      routes: [
        GoRouteData.$route(
          path: '/',
          hasOverriddenOnExit: false,
          factory: $HomeRoute._fromState,
        ),
        GoRouteData.$route(
          path: '/notifications',
          hasOverriddenOnExit: false,
          factory: $NotificationsRoute._fromState,
        ),
        GoRouteData.$route(
          path: '/messages',
          hasOverriddenOnExit: false,
          factory: $MessagesRoute._fromState,
        ),
      ],
    ),
    StatefulShellBranchData.$branch(
      routes: [
        GoRouteData.$route(
          path: '/discover',
          hasOverriddenOnExit: false,
          factory: $ExploreRoute._fromState,
        ),
      ],
    ),
    StatefulShellBranchData.$branch(
      routes: [
        GoRouteData.$route(
          path: '/measure',
          hasOverriddenOnExit: false,
          factory: $MeasureRoute._fromState,
        ),
      ],
    ),
    StatefulShellBranchData.$branch(
      routes: [
        GoRouteData.$route(
          path: '/reels',
          hasOverriddenOnExit: false,
          factory: $ReelsRoute._fromState,
        ),
      ],
    ),
    StatefulShellBranchData.$branch(
      routes: [
        GoRouteData.$route(
          path: '/profile',
          hasOverriddenOnExit: false,
          factory: $ProfileRoute._fromState,
        ),
        GoRouteData.$route(
          path: '/orders',
          hasOverriddenOnExit: false,
          factory: $OrdersRoute._fromState,
        ),
        GoRouteData.$route(
          path: '/settings',
          hasOverriddenOnExit: false,
          factory: $SettingsRoute._fromState,
        ),
        GoRouteData.$route(
          path: '/studio',
          hasOverriddenOnExit: false,
          factory: $DesignerStudioRoute._fromState,
        ),
      ],
    ),
  ],
);

extension $AppShellRouteExtension on AppShellRoute {
  static AppShellRoute _fromState(GoRouterState state) => const AppShellRoute();
}

mixin $HomeRoute on GoRouteData {
  static HomeRoute _fromState(GoRouterState state) => const HomeRoute();

  @override
  String get location => GoRouteData.$location('/');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $NotificationsRoute on GoRouteData {
  static NotificationsRoute _fromState(GoRouterState state) =>
      const NotificationsRoute();

  @override
  String get location => GoRouteData.$location('/notifications');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $MessagesRoute on GoRouteData {
  static MessagesRoute _fromState(GoRouterState state) => const MessagesRoute();

  @override
  String get location => GoRouteData.$location('/messages');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ExploreRoute on GoRouteData {
  static ExploreRoute _fromState(GoRouterState state) => const ExploreRoute();

  @override
  String get location => GoRouteData.$location('/discover');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $MeasureRoute on GoRouteData {
  static MeasureRoute _fromState(GoRouterState state) => const MeasureRoute();

  @override
  String get location => GoRouteData.$location('/measure');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ReelsRoute on GoRouteData {
  static ReelsRoute _fromState(GoRouterState state) => const ReelsRoute();

  @override
  String get location => GoRouteData.$location('/reels');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ProfileRoute on GoRouteData {
  static ProfileRoute _fromState(GoRouterState state) => const ProfileRoute();

  @override
  String get location => GoRouteData.$location('/profile');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $OrdersRoute on GoRouteData {
  static OrdersRoute _fromState(GoRouterState state) => const OrdersRoute();

  @override
  String get location => GoRouteData.$location('/orders');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $SettingsRoute on GoRouteData {
  static SettingsRoute _fromState(GoRouterState state) => const SettingsRoute();

  @override
  String get location => GoRouteData.$location('/settings');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $DesignerStudioRoute on GoRouteData {
  static DesignerStudioRoute _fromState(GoRouterState state) =>
      const DesignerStudioRoute();

  @override
  String get location => GoRouteData.$location('/studio');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $legacyExploreRoute => GoRouteData.$route(
  path: '/explore',
  hasOverriddenOnExit: false,
  factory: $LegacyExploreRoute._fromState,
);

mixin $LegacyExploreRoute on GoRouteData {
  static LegacyExploreRoute _fromState(GoRouterState state) =>
      const LegacyExploreRoute();

  @override
  String get location => GoRouteData.$location('/explore');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $signInRoute => GoRouteData.$route(
  path: '/signin',
  hasOverriddenOnExit: false,
  factory: $SignInRoute._fromState,
);

mixin $SignInRoute on GoRouteData {
  static SignInRoute _fromState(GoRouterState state) => const SignInRoute();

  @override
  String get location => GoRouteData.$location('/signin');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $emailRequestRoute => GoRouteData.$route(
  path: '/signin/email',
  hasOverriddenOnExit: false,
  factory: $EmailRequestRoute._fromState,
);

mixin $EmailRequestRoute on GoRouteData {
  static EmailRequestRoute _fromState(GoRouterState state) =>
      const EmailRequestRoute();

  @override
  String get location => GoRouteData.$location('/signin/email');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $emailCodeRoute => GoRouteData.$route(
  path: '/signin/code',
  hasOverriddenOnExit: false,
  factory: $EmailCodeRoute._fromState,
);

mixin $EmailCodeRoute on GoRouteData {
  static EmailCodeRoute _fromState(GoRouterState state) =>
      const EmailCodeRoute();

  @override
  String get location => GoRouteData.$location('/signin/code');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $ageConsentRoute => GoRouteData.$route(
  path: '/onboarding/age',
  hasOverriddenOnExit: false,
  factory: $AgeConsentRoute._fromState,
);

mixin $AgeConsentRoute on GoRouteData {
  static AgeConsentRoute _fromState(GoRouterState state) =>
      const AgeConsentRoute();

  @override
  String get location => GoRouteData.$location('/onboarding/age');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $onboardingRoute => GoRouteData.$route(
  path: '/welcome',
  hasOverriddenOnExit: false,
  factory: $OnboardingRoute._fromState,
);

mixin $OnboardingRoute on GoRouteData {
  static OnboardingRoute _fromState(GoRouterState state) =>
      const OnboardingRoute();

  @override
  String get location => GoRouteData.$location('/welcome');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $captureRoute => GoRouteData.$route(
  path: '/capture',
  hasOverriddenOnExit: false,
  factory: $CaptureRoute._fromState,
);

mixin $CaptureRoute on GoRouteData {
  static CaptureRoute _fromState(GoRouterState state) => const CaptureRoute();

  @override
  String get location => GoRouteData.$location('/capture');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $captureGuideRoute => GoRouteData.$route(
  path: '/capture/guide',
  hasOverriddenOnExit: false,
  factory: $CaptureGuideRoute._fromState,
);

mixin $CaptureGuideRoute on GoRouteData {
  static CaptureGuideRoute _fromState(GoRouterState state) =>
      const CaptureGuideRoute();

  @override
  String get location => GoRouteData.$location('/capture/guide');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $manualEntryRoute => GoRouteData.$route(
  path: '/capture/manual',
  hasOverriddenOnExit: false,
  factory: $ManualEntryRoute._fromState,
);

mixin $ManualEntryRoute on GoRouteData {
  static ManualEntryRoute _fromState(GoRouterState state) =>
      const ManualEntryRoute();

  @override
  String get location => GoRouteData.$location('/capture/manual');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $vaultRoute => GoRouteData.$route(
  path: '/vault',
  hasOverriddenOnExit: false,
  factory: $VaultRoute._fromState,
);

mixin $VaultRoute on GoRouteData {
  static VaultRoute _fromState(GoRouterState state) => const VaultRoute();

  @override
  String get location => GoRouteData.$location('/vault');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $earningsRoute => GoRouteData.$route(
  path: '/earnings',
  hasOverriddenOnExit: false,
  factory: $EarningsRoute._fromState,
);

mixin $EarningsRoute on GoRouteData {
  static EarningsRoute _fromState(GoRouterState state) => const EarningsRoute();

  @override
  String get location => GoRouteData.$location('/earnings');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $clientBookRoute => GoRouteData.$route(
  path: '/studio/clients',
  hasOverriddenOnExit: false,
  factory: $ClientBookRoute._fromState,
  routes: [
    GoRouteData.$route(
      path: ':id',
      hasOverriddenOnExit: false,
      factory: $ClientRoute._fromState,
    ),
  ],
);

mixin $ClientBookRoute on GoRouteData {
  static ClientBookRoute _fromState(GoRouterState state) =>
      const ClientBookRoute();

  @override
  String get location => GoRouteData.$location('/studio/clients');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ClientRoute on GoRouteData {
  static ClientRoute _fromState(GoRouterState state) =>
      ClientRoute(id: state.pathParameters['id']!);

  ClientRoute get _self => this as ClientRoute;

  @override
  String get location =>
      GoRouteData.$location('/studio/clients/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $measurementSharingRoute => GoRouteData.$route(
  path: '/settings/measurement-sharing',
  hasOverriddenOnExit: false,
  factory: $MeasurementSharingRoute._fromState,
);

mixin $MeasurementSharingRoute on GoRouteData {
  static MeasurementSharingRoute _fromState(GoRouterState state) =>
      const MeasurementSharingRoute();

  @override
  String get location => GoRouteData.$location('/settings/measurement-sharing');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $postDetailRoute => GoRouteData.$route(
  path: '/post/:id',
  hasOverriddenOnExit: false,
  factory: $PostDetailRoute._fromState,
  routes: [
    GoRouteData.$route(
      path: 'comments',
      hasOverriddenOnExit: false,
      factory: $PostCommentsRoute._fromState,
    ),
  ],
);

mixin $PostDetailRoute on GoRouteData {
  static PostDetailRoute _fromState(GoRouterState state) =>
      PostDetailRoute(id: state.pathParameters['id']!);

  PostDetailRoute get _self => this as PostDetailRoute;

  @override
  String get location =>
      GoRouteData.$location('/post/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $PostCommentsRoute on GoRouteData {
  static PostCommentsRoute _fromState(GoRouterState state) =>
      PostCommentsRoute(id: state.pathParameters['id']!);

  PostCommentsRoute get _self => this as PostCommentsRoute;

  @override
  String get location =>
      GoRouteData.$location('/post/${Uri.encodeComponent(_self.id)}/comments');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $composerRoute => GoRouteData.$route(
  path: '/create/post',
  hasOverriddenOnExit: false,
  factory: $ComposerRoute._fromState,
);

mixin $ComposerRoute on GoRouteData {
  static ComposerRoute _fromState(GoRouterState state) => const ComposerRoute();

  @override
  String get location => GoRouteData.$location('/create/post');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $requestRoute => GoRouteData.$route(
  path: '/request/:postId',
  hasOverriddenOnExit: false,
  factory: $RequestRoute._fromState,
);

mixin $RequestRoute on GoRouteData {
  static RequestRoute _fromState(GoRouterState state) => RequestRoute(
    postId: state.pathParameters['postId']!,
    fabricId: state.uri.queryParameters['fabric-id'],
    colourId: state.uri.queryParameters['colour-id'],
  );

  RequestRoute get _self => this as RequestRoute;

  @override
  String get location => GoRouteData.$location(
    '/request/${Uri.encodeComponent(_self.postId)}',
    queryParams: {
      if (_self.fabricId != null) 'fabric-id': _self.fabricId,
      if (_self.colourId != null) 'colour-id': _self.colourId,
    },
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $tryOnRoute => GoRouteData.$route(
  path: '/try-on/:postId',
  hasOverriddenOnExit: false,
  factory: $TryOnRoute._fromState,
);

mixin $TryOnRoute on GoRouteData {
  static TryOnRoute _fromState(GoRouterState state) =>
      TryOnRoute(postId: state.pathParameters['postId']!);

  TryOnRoute get _self => this as TryOnRoute;

  @override
  String get location =>
      GoRouteData.$location('/try-on/${Uri.encodeComponent(_self.postId)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $sketchStudioRoute => GoRouteData.$route(
  path: '/designer/sketch',
  hasOverriddenOnExit: false,
  factory: $SketchStudioRoute._fromState,
);

mixin $SketchStudioRoute on GoRouteData {
  static SketchStudioRoute _fromState(GoRouterState state) =>
      const SketchStudioRoute();

  @override
  String get location => GoRouteData.$location('/designer/sketch');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $orderDetailRoute => GoRouteData.$route(
  path: '/orders/:id',
  hasOverriddenOnExit: false,
  factory: $OrderDetailRoute._fromState,
);

mixin $OrderDetailRoute on GoRouteData {
  static OrderDetailRoute _fromState(GoRouterState state) =>
      OrderDetailRoute(id: state.pathParameters['id']!);

  OrderDetailRoute get _self => this as OrderDetailRoute;

  @override
  String get location =>
      GoRouteData.$location('/orders/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $editProfileRoute => GoRouteData.$route(
  path: '/profile/edit',
  hasOverriddenOnExit: false,
  factory: $EditProfileRoute._fromState,
);

mixin $EditProfileRoute on GoRouteData {
  static EditProfileRoute _fromState(GoRouterState state) =>
      const EditProfileRoute();

  @override
  String get location => GoRouteData.$location('/profile/edit');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $publicProfileRoute => GoRouteData.$route(
  path: '/profile/:username',
  hasOverriddenOnExit: false,
  factory: $PublicProfileRoute._fromState,
  routes: [
    GoRouteData.$route(
      path: 'followers',
      hasOverriddenOnExit: false,
      factory: $FollowersRoute._fromState,
    ),
    GoRouteData.$route(
      path: 'following',
      hasOverriddenOnExit: false,
      factory: $FollowingRoute._fromState,
    ),
  ],
);

mixin $PublicProfileRoute on GoRouteData {
  static PublicProfileRoute _fromState(GoRouterState state) =>
      PublicProfileRoute(username: state.pathParameters['username']!);

  PublicProfileRoute get _self => this as PublicProfileRoute;

  @override
  String get location =>
      GoRouteData.$location('/profile/${Uri.encodeComponent(_self.username)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $FollowersRoute on GoRouteData {
  static FollowersRoute _fromState(GoRouterState state) =>
      FollowersRoute(username: state.pathParameters['username']!);

  FollowersRoute get _self => this as FollowersRoute;

  @override
  String get location => GoRouteData.$location(
    '/profile/${Uri.encodeComponent(_self.username)}/followers',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $FollowingRoute on GoRouteData {
  static FollowingRoute _fromState(GoRouterState state) =>
      FollowingRoute(username: state.pathParameters['username']!);

  FollowingRoute get _self => this as FollowingRoute;

  @override
  String get location => GoRouteData.$location(
    '/profile/${Uri.encodeComponent(_self.username)}/following',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $notificationSettingsRoute => GoRouteData.$route(
  path: '/settings/notifications',
  hasOverriddenOnExit: false,
  factory: $NotificationSettingsRoute._fromState,
);

mixin $NotificationSettingsRoute on GoRouteData {
  static NotificationSettingsRoute _fromState(GoRouterState state) =>
      const NotificationSettingsRoute();

  @override
  String get location => GoRouteData.$location('/settings/notifications');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $privacySettingsRoute => GoRouteData.$route(
  path: '/settings/privacy',
  hasOverriddenOnExit: false,
  factory: $PrivacySettingsRoute._fromState,
);

mixin $PrivacySettingsRoute on GoRouteData {
  static PrivacySettingsRoute _fromState(GoRouterState state) =>
      const PrivacySettingsRoute();

  @override
  String get location => GoRouteData.$location('/settings/privacy');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $blockedAccountsRoute => GoRouteData.$route(
  path: '/settings/privacy/blocked',
  hasOverriddenOnExit: false,
  factory: $BlockedAccountsRoute._fromState,
);

mixin $BlockedAccountsRoute on GoRouteData {
  static BlockedAccountsRoute _fromState(GoRouterState state) =>
      const BlockedAccountsRoute();

  @override
  String get location => GoRouteData.$location('/settings/privacy/blocked');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $accountDataRoute => GoRouteData.$route(
  path: '/settings/account',
  hasOverriddenOnExit: false,
  factory: $AccountDataRoute._fromState,
);

mixin $AccountDataRoute on GoRouteData {
  static AccountDataRoute _fromState(GoRouterState state) =>
      const AccountDataRoute();

  @override
  String get location => GoRouteData.$location('/settings/account');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $appearanceRoute => GoRouteData.$route(
  path: '/settings/appearance',
  hasOverriddenOnExit: false,
  factory: $AppearanceRoute._fromState,
);

mixin $AppearanceRoute on GoRouteData {
  static AppearanceRoute _fromState(GoRouterState state) =>
      const AppearanceRoute();

  @override
  String get location => GoRouteData.$location('/settings/appearance');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $bodySettingsRoute => GoRouteData.$route(
  path: '/settings/body',
  hasOverriddenOnExit: false,
  factory: $BodySettingsRoute._fromState,
);

mixin $BodySettingsRoute on GoRouteData {
  static BodySettingsRoute _fromState(GoRouterState state) =>
      const BodySettingsRoute();

  @override
  String get location => GoRouteData.$location('/settings/body');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $bodyChoiceRoute => GoRouteData.$route(
  path: '/onboarding/body',
  hasOverriddenOnExit: false,
  factory: $BodyChoiceRoute._fromState,
);

mixin $BodyChoiceRoute on GoRouteData {
  static BodyChoiceRoute _fromState(GoRouterState state) =>
      const BodyChoiceRoute();

  @override
  String get location => GoRouteData.$location('/onboarding/body');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $parentApprovalRoute => GoRouteData.$route(
  path: '/settings/parent-approval',
  hasOverriddenOnExit: false,
  factory: $ParentApprovalRoute._fromState,
);

mixin $ParentApprovalRoute on GoRouteData {
  static ParentApprovalRoute _fromState(GoRouterState state) =>
      const ParentApprovalRoute();

  @override
  String get location => GoRouteData.$location('/settings/parent-approval');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $parentHoldRoute => GoRouteData.$route(
  path: '/parent-approval',
  hasOverriddenOnExit: false,
  factory: $ParentHoldRoute._fromState,
);

mixin $ParentHoldRoute on GoRouteData {
  static ParentHoldRoute _fromState(GoRouterState state) =>
      const ParentHoldRoute();

  @override
  String get location => GoRouteData.$location('/parent-approval');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $helpSupportRoute => GoRouteData.$route(
  path: '/settings/help',
  hasOverriddenOnExit: false,
  factory: $HelpSupportRoute._fromState,
);

mixin $HelpSupportRoute on GoRouteData {
  static HelpSupportRoute _fromState(GoRouterState state) =>
      const HelpSupportRoute();

  @override
  String get location => GoRouteData.$location('/settings/help');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $designerOnboardingRoute => GoRouteData.$route(
  path: '/designer/onboarding',
  hasOverriddenOnExit: false,
  factory: $DesignerOnboardingRoute._fromState,
);

mixin $DesignerOnboardingRoute on GoRouteData {
  static DesignerOnboardingRoute _fromState(GoRouterState state) =>
      const DesignerOnboardingRoute();

  @override
  String get location => GoRouteData.$location('/designer/onboarding');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $payoutAccountRoute => GoRouteData.$route(
  path: '/designer/onboarding/payout',
  hasOverriddenOnExit: false,
  factory: $PayoutAccountRoute._fromState,
);

mixin $PayoutAccountRoute on GoRouteData {
  static PayoutAccountRoute _fromState(GoRouterState state) =>
      const PayoutAccountRoute();

  @override
  String get location => GoRouteData.$location('/designer/onboarding/payout');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $newMessageRoute => GoRouteData.$route(
  path: '/messages/new',
  hasOverriddenOnExit: false,
  factory: $NewMessageRoute._fromState,
);

mixin $NewMessageRoute on GoRouteData {
  static NewMessageRoute _fromState(GoRouterState state) =>
      const NewMessageRoute();

  @override
  String get location => GoRouteData.$location('/messages/new');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $orderThreadRoute => GoRouteData.$route(
  path: '/messages/order/:orderId',
  hasOverriddenOnExit: false,
  factory: $OrderThreadRoute._fromState,
);

mixin $OrderThreadRoute on GoRouteData {
  static OrderThreadRoute _fromState(GoRouterState state) =>
      OrderThreadRoute(orderId: state.pathParameters['orderId']!);

  OrderThreadRoute get _self => this as OrderThreadRoute;

  @override
  String get location => GoRouteData.$location(
    '/messages/order/${Uri.encodeComponent(_self.orderId)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $chatRoute => GoRouteData.$route(
  path: '/messages/:id',
  hasOverriddenOnExit: false,
  factory: $ChatRoute._fromState,
);

mixin $ChatRoute on GoRouteData {
  static ChatRoute _fromState(GoRouterState state) =>
      ChatRoute(id: state.pathParameters['id']!);

  ChatRoute get _self => this as ChatRoute;

  @override
  String get location =>
      GoRouteData.$location('/messages/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $ownStoryRoute => GoRouteData.$route(
  path: '/stories/own',
  hasOverriddenOnExit: false,
  factory: $OwnStoryRoute._fromState,
);

mixin $OwnStoryRoute on GoRouteData {
  static OwnStoryRoute _fromState(GoRouterState state) => const OwnStoryRoute();

  @override
  String get location => GoRouteData.$location('/stories/own');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $storyViewerRoute => GoRouteData.$route(
  path: '/stories/:username',
  hasOverriddenOnExit: false,
  factory: $StoryViewerRoute._fromState,
);

mixin $StoryViewerRoute on GoRouteData {
  static StoryViewerRoute _fromState(GoRouterState state) =>
      StoryViewerRoute(username: state.pathParameters['username']!);

  StoryViewerRoute get _self => this as StoryViewerRoute;

  @override
  String get location =>
      GoRouteData.$location('/stories/${Uri.encodeComponent(_self.username)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $storyCreatorRoute => GoRouteData.$route(
  path: '/create/story',
  hasOverriddenOnExit: false,
  factory: $StoryCreatorRoute._fromState,
);

mixin $StoryCreatorRoute on GoRouteData {
  static StoryCreatorRoute _fromState(GoRouterState state) =>
      const StoryCreatorRoute();

  @override
  String get location => GoRouteData.$location('/create/story');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $reelRecordRoute => GoRouteData.$route(
  path: '/create/reel',
  hasOverriddenOnExit: false,
  factory: $ReelRecordRoute._fromState,
  routes: [
    GoRouteData.$route(
      path: 'details',
      hasOverriddenOnExit: false,
      factory: $ReelDetailsRoute._fromState,
    ),
    GoRouteData.$route(
      path: 'posting',
      hasOverriddenOnExit: false,
      factory: $ReelPostingRoute._fromState,
    ),
  ],
);

mixin $ReelRecordRoute on GoRouteData {
  static ReelRecordRoute _fromState(GoRouterState state) =>
      const ReelRecordRoute();

  @override
  String get location => GoRouteData.$location('/create/reel');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ReelDetailsRoute on GoRouteData {
  static ReelDetailsRoute _fromState(GoRouterState state) =>
      const ReelDetailsRoute();

  @override
  String get location => GoRouteData.$location('/create/reel/details');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

mixin $ReelPostingRoute on GoRouteData {
  static ReelPostingRoute _fromState(GoRouterState state) =>
      const ReelPostingRoute();

  @override
  String get location => GoRouteData.$location('/create/reel/posting');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $runwaysRoute => GoRouteData.$route(
  path: '/runways',
  hasOverriddenOnExit: false,
  factory: $RunwaysRoute._fromState,
);

mixin $RunwaysRoute on GoRouteData {
  static RunwaysRoute _fromState(GoRouterState state) => const RunwaysRoute();

  @override
  String get location => GoRouteData.$location('/runways');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $goLiveRoute => GoRouteData.$route(
  path: '/live/go',
  hasOverriddenOnExit: false,
  factory: $GoLiveRoute._fromState,
);

mixin $GoLiveRoute on GoRouteData {
  static GoLiveRoute _fromState(GoRouterState state) => const GoLiveRoute();

  @override
  String get location => GoRouteData.$location('/live/go');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $goLiveBroadcastRoute => GoRouteData.$route(
  path: '/live/go/broadcast/:id',
  hasOverriddenOnExit: false,
  factory: $GoLiveBroadcastRoute._fromState,
);

mixin $GoLiveBroadcastRoute on GoRouteData {
  static GoLiveBroadcastRoute _fromState(GoRouterState state) =>
      GoLiveBroadcastRoute(id: state.pathParameters['id']!);

  GoLiveBroadcastRoute get _self => this as GoLiveBroadcastRoute;

  @override
  String get location => GoRouteData.$location(
    '/live/go/broadcast/${Uri.encodeComponent(_self.id)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $goLiveSummaryRoute => GoRouteData.$route(
  path: '/live/go/summary/:id',
  hasOverriddenOnExit: false,
  factory: $GoLiveSummaryRoute._fromState,
);

mixin $GoLiveSummaryRoute on GoRouteData {
  static GoLiveSummaryRoute _fromState(GoRouterState state) =>
      GoLiveSummaryRoute(id: state.pathParameters['id']!);

  GoLiveSummaryRoute get _self => this as GoLiveSummaryRoute;

  @override
  String get location => GoRouteData.$location(
    '/live/go/summary/${Uri.encodeComponent(_self.id)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $liveViewerRoute => GoRouteData.$route(
  path: '/live/:id',
  hasOverriddenOnExit: false,
  factory: $LiveViewerRoute._fromState,
);

mixin $LiveViewerRoute on GoRouteData {
  static LiveViewerRoute _fromState(GoRouterState state) =>
      LiveViewerRoute(id: state.pathParameters['id']!);

  LiveViewerRoute get _self => this as LiveViewerRoute;

  @override
  String get location =>
      GoRouteData.$location('/live/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventsRoute => GoRouteData.$route(
  path: '/events',
  hasOverriddenOnExit: false,
  factory: $EventsRoute._fromState,
);

mixin $EventsRoute on GoRouteData {
  static EventsRoute _fromState(GoRouterState state) => const EventsRoute();

  @override
  String get location => GoRouteData.$location('/events');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventCreateRoute => GoRouteData.$route(
  path: '/events/new',
  hasOverriddenOnExit: false,
  factory: $EventCreateRoute._fromState,
);

mixin $EventCreateRoute on GoRouteData {
  static EventCreateRoute _fromState(GoRouterState state) =>
      const EventCreateRoute();

  @override
  String get location => GoRouteData.$location('/events/new');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $myEventsRoute => GoRouteData.$route(
  path: '/events/mine',
  hasOverriddenOnExit: false,
  factory: $MyEventsRoute._fromState,
);

mixin $MyEventsRoute on GoRouteData {
  static MyEventsRoute _fromState(GoRouterState state) => const MyEventsRoute();

  @override
  String get location => GoRouteData.$location('/events/mine');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventEditRoute => GoRouteData.$route(
  path: '/events/:id/edit',
  hasOverriddenOnExit: false,
  factory: $EventEditRoute._fromState,
);

mixin $EventEditRoute on GoRouteData {
  static EventEditRoute _fromState(GoRouterState state) =>
      EventEditRoute(id: state.pathParameters['id']!);

  EventEditRoute get _self => this as EventEditRoute;

  @override
  String get location =>
      GoRouteData.$location('/events/${Uri.encodeComponent(_self.id)}/edit');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventTicketsRoute => GoRouteData.$route(
  path: '/events/:id/tickets',
  hasOverriddenOnExit: false,
  factory: $EventTicketsRoute._fromState,
);

mixin $EventTicketsRoute on GoRouteData {
  static EventTicketsRoute _fromState(GoRouterState state) =>
      EventTicketsRoute(id: state.pathParameters['id']!);

  EventTicketsRoute get _self => this as EventTicketsRoute;

  @override
  String get location =>
      GoRouteData.$location('/events/${Uri.encodeComponent(_self.id)}/tickets');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventInvitesRoute => GoRouteData.$route(
  path: '/events/:id/invites',
  hasOverriddenOnExit: false,
  factory: $EventInvitesRoute._fromState,
);

mixin $EventInvitesRoute on GoRouteData {
  static EventInvitesRoute _fromState(GoRouterState state) =>
      EventInvitesRoute(id: state.pathParameters['id']!);

  EventInvitesRoute get _self => this as EventInvitesRoute;

  @override
  String get location =>
      GoRouteData.$location('/events/${Uri.encodeComponent(_self.id)}/invites');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $ticketsRoute => GoRouteData.$route(
  path: '/tickets',
  hasOverriddenOnExit: false,
  factory: $TicketsRoute._fromState,
);

mixin $TicketsRoute on GoRouteData {
  static TicketsRoute _fromState(GoRouterState state) => const TicketsRoute();

  @override
  String get location => GoRouteData.$location('/tickets');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventInviteInboxRoute => GoRouteData.$route(
  path: '/event-invites',
  hasOverriddenOnExit: false,
  factory: $EventInviteInboxRoute._fromState,
);

mixin $EventInviteInboxRoute on GoRouteData {
  static EventInviteInboxRoute _fromState(GoRouterState state) =>
      const EventInviteInboxRoute();

  @override
  String get location => GoRouteData.$location('/event-invites');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventRoute => GoRouteData.$route(
  path: '/events/:id',
  hasOverriddenOnExit: false,
  factory: $EventRoute._fromState,
);

mixin $EventRoute on GoRouteData {
  static EventRoute _fromState(GoRouterState state) =>
      EventRoute(id: state.pathParameters['id']!);

  EventRoute get _self => this as EventRoute;

  @override
  String get location =>
      GoRouteData.$location('/events/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $underReviewRoute => GoRouteData.$route(
  path: '/under-review/:id',
  hasOverriddenOnExit: false,
  factory: $UnderReviewRoute._fromState,
);

mixin $UnderReviewRoute on GoRouteData {
  static UnderReviewRoute _fromState(GoRouterState state) =>
      UnderReviewRoute(id: state.pathParameters['id']!);

  UnderReviewRoute get _self => this as UnderReviewRoute;

  @override
  String get location =>
      GoRouteData.$location('/under-review/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventAttendeesRoute => GoRouteData.$route(
  path: '/events/:id/attendees',
  hasOverriddenOnExit: false,
  factory: $EventAttendeesRoute._fromState,
);

mixin $EventAttendeesRoute on GoRouteData {
  static EventAttendeesRoute _fromState(GoRouterState state) =>
      EventAttendeesRoute(id: state.pathParameters['id']!);

  EventAttendeesRoute get _self => this as EventAttendeesRoute;

  @override
  String get location => GoRouteData.$location(
    '/events/${Uri.encodeComponent(_self.id)}/attendees',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $fashionWeeksRoute => GoRouteData.$route(
  path: '/fashion-weeks',
  hasOverriddenOnExit: false,
  factory: $FashionWeeksRoute._fromState,
);

mixin $FashionWeeksRoute on GoRouteData {
  static FashionWeeksRoute _fromState(GoRouterState state) =>
      const FashionWeeksRoute();

  @override
  String get location => GoRouteData.$location('/fashion-weeks');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $fashionWeekRoute => GoRouteData.$route(
  path: '/fashion-weeks/:id',
  hasOverriddenOnExit: false,
  factory: $FashionWeekRoute._fromState,
);

mixin $FashionWeekRoute on GoRouteData {
  static FashionWeekRoute _fromState(GoRouterState state) =>
      FashionWeekRoute(id: state.pathParameters['id']!);

  FashionWeekRoute get _self => this as FashionWeekRoute;

  @override
  String get location =>
      GoRouteData.$location('/fashion-weeks/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adsManagerRoute => GoRouteData.$route(
  path: '/ads',
  hasOverriddenOnExit: false,
  factory: $AdsManagerRoute._fromState,
);

mixin $AdsManagerRoute on GoRouteData {
  static AdsManagerRoute _fromState(GoRouterState state) =>
      const AdsManagerRoute();

  @override
  String get location => GoRouteData.$location('/ads');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adsCreateRoute => GoRouteData.$route(
  path: '/ads/new',
  hasOverriddenOnExit: false,
  factory: $AdsCreateRoute._fromState,
);

mixin $AdsCreateRoute on GoRouteData {
  static AdsCreateRoute _fromState(GoRouterState state) =>
      const AdsCreateRoute();

  @override
  String get location => GoRouteData.$location('/ads/new');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adReceiptsRoute => GoRouteData.$route(
  path: '/ads/receipts',
  hasOverriddenOnExit: false,
  factory: $AdReceiptsRoute._fromState,
);

mixin $AdReceiptsRoute on GoRouteData {
  static AdReceiptsRoute _fromState(GoRouterState state) =>
      const AdReceiptsRoute();

  @override
  String get location => GoRouteData.$location('/ads/receipts');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adsCampaignRoute => GoRouteData.$route(
  path: '/ads/:id',
  hasOverriddenOnExit: false,
  factory: $AdsCampaignRoute._fromState,
);

mixin $AdsCampaignRoute on GoRouteData {
  static AdsCampaignRoute _fromState(GoRouterState state) =>
      AdsCampaignRoute(id: state.pathParameters['id']!);

  AdsCampaignRoute get _self => this as AdsCampaignRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $campaignReviewRoute => GoRouteData.$route(
  path: '/ads/:id/review',
  hasOverriddenOnExit: false,
  factory: $CampaignReviewRoute._fromState,
);

mixin $CampaignReviewRoute on GoRouteData {
  static CampaignReviewRoute _fromState(GoRouterState state) =>
      CampaignReviewRoute(id: state.pathParameters['id']!);

  CampaignReviewRoute get _self => this as CampaignReviewRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}/review');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adEditRoute => GoRouteData.$route(
  path: '/ads/:id/edit',
  hasOverriddenOnExit: false,
  factory: $AdEditRoute._fromState,
);

mixin $AdEditRoute on GoRouteData {
  static AdEditRoute _fromState(GoRouterState state) =>
      AdEditRoute(id: state.pathParameters['id']!);

  AdEditRoute get _self => this as AdEditRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}/edit');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adPaymentRoute => GoRouteData.$route(
  path: '/ads/:id/pay',
  hasOverriddenOnExit: false,
  factory: $AdPaymentRoute._fromState,
);

mixin $AdPaymentRoute on GoRouteData {
  static AdPaymentRoute _fromState(GoRouterState state) =>
      AdPaymentRoute(id: state.pathParameters['id']!);

  AdPaymentRoute get _self => this as AdPaymentRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}/pay');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adEndRoute => GoRouteData.$route(
  path: '/ads/:id/end',
  hasOverriddenOnExit: false,
  factory: $AdEndRoute._fromState,
);

mixin $AdEndRoute on GoRouteData {
  static AdEndRoute _fromState(GoRouterState state) =>
      AdEndRoute(id: state.pathParameters['id']!);

  AdEndRoute get _self => this as AdEndRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}/end');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $adAddBudgetRoute => GoRouteData.$route(
  path: '/ads/:id/add-budget',
  hasOverriddenOnExit: false,
  factory: $AdAddBudgetRoute._fromState,
);

mixin $AdAddBudgetRoute on GoRouteData {
  static AdAddBudgetRoute _fromState(GoRouterState state) =>
      AdAddBudgetRoute(id: state.pathParameters['id']!);

  AdAddBudgetRoute get _self => this as AdAddBudgetRoute;

  @override
  String get location =>
      GoRouteData.$location('/ads/${Uri.encodeComponent(_self.id)}/add-budget');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $rolesSettingsRoute => GoRouteData.$route(
  path: '/settings/roles',
  hasOverriddenOnExit: false,
  factory: $RolesSettingsRoute._fromState,
);

mixin $RolesSettingsRoute on GoRouteData {
  static RolesSettingsRoute _fromState(GoRouterState state) =>
      const RolesSettingsRoute();

  @override
  String get location => GoRouteData.$location('/settings/roles');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $pressRoute => GoRouteData.$route(
  path: '/press',
  hasOverriddenOnExit: false,
  factory: $PressRoute._fromState,
);

mixin $PressRoute on GoRouteData {
  static PressRoute _fromState(GoRouterState state) => const PressRoute();

  @override
  String get location => GoRouteData.$location('/press');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $pressReplaysRoute => GoRouteData.$route(
  path: '/press/replays',
  hasOverriddenOnExit: false,
  factory: $PressReplaysRoute._fromState,
);

mixin $PressReplaysRoute on GoRouteData {
  static PressReplaysRoute _fromState(GoRouterState state) =>
      const PressReplaysRoute();

  @override
  String get location => GoRouteData.$location('/press/replays');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $pressProfileRoute => GoRouteData.$route(
  path: '/press-profile/:username',
  hasOverriddenOnExit: false,
  factory: $PressProfileRoute._fromState,
);

mixin $PressProfileRoute on GoRouteData {
  static PressProfileRoute _fromState(GoRouterState state) =>
      PressProfileRoute(username: state.pathParameters['username']!);

  PressProfileRoute get _self => this as PressProfileRoute;

  @override
  String get location => GoRouteData.$location(
    '/press-profile/${Uri.encodeComponent(_self.username)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $staffVerificationsRoute => GoRouteData.$route(
  path: '/staff/verifications',
  hasOverriddenOnExit: false,
  factory: $StaffVerificationsRoute._fromState,
);

mixin $StaffVerificationsRoute on GoRouteData {
  static StaffVerificationsRoute _fromState(GoRouterState state) =>
      const StaffVerificationsRoute();

  @override
  String get location => GoRouteData.$location('/staff/verifications');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $designerPressKitRoute => GoRouteData.$route(
  path: '/press-kit/designer/:username',
  hasOverriddenOnExit: false,
  factory: $DesignerPressKitRoute._fromState,
);

mixin $DesignerPressKitRoute on GoRouteData {
  static DesignerPressKitRoute _fromState(GoRouterState state) =>
      DesignerPressKitRoute(username: state.pathParameters['username']!);

  DesignerPressKitRoute get _self => this as DesignerPressKitRoute;

  @override
  String get location => GoRouteData.$location(
    '/press-kit/designer/${Uri.encodeComponent(_self.username)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventPressKitRoute => GoRouteData.$route(
  path: '/events/:id/press-kit',
  hasOverriddenOnExit: false,
  factory: $EventPressKitRoute._fromState,
);

mixin $EventPressKitRoute on GoRouteData {
  static EventPressKitRoute _fromState(GoRouterState state) =>
      EventPressKitRoute(id: state.pathParameters['id']!);

  EventPressKitRoute get _self => this as EventPressKitRoute;

  @override
  String get location => GoRouteData.$location(
    '/events/${Uri.encodeComponent(_self.id)}/press-kit',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $eventPressRoute => GoRouteData.$route(
  path: '/events/:id/press',
  hasOverriddenOnExit: false,
  factory: $EventPressRoute._fromState,
);

mixin $EventPressRoute on GoRouteData {
  static EventPressRoute _fromState(GoRouterState state) =>
      EventPressRoute(id: state.pathParameters['id']!);

  EventPressRoute get _self => this as EventPressRoute;

  @override
  String get location =>
      GoRouteData.$location('/events/${Uri.encodeComponent(_self.id)}/press');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $buyerRoute => GoRouteData.$route(
  path: '/buyer',
  hasOverriddenOnExit: false,
  factory: $BuyerRoute._fromState,
);

mixin $BuyerRoute on GoRouteData {
  static BuyerRoute _fromState(GoRouterState state) => const BuyerRoute();

  @override
  String get location => GoRouteData.$location('/buyer');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $wholesaleOrdersRoute => GoRouteData.$route(
  path: '/wholesale/orders',
  hasOverriddenOnExit: false,
  factory: $WholesaleOrdersRoute._fromState,
);

mixin $WholesaleOrdersRoute on GoRouteData {
  static WholesaleOrdersRoute _fromState(GoRouterState state) =>
      const WholesaleOrdersRoute();

  @override
  String get location => GoRouteData.$location('/wholesale/orders');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $wholesaleOrderRoute => GoRouteData.$route(
  path: '/wholesale/orders/:id',
  hasOverriddenOnExit: false,
  factory: $WholesaleOrderRoute._fromState,
);

mixin $WholesaleOrderRoute on GoRouteData {
  static WholesaleOrderRoute _fromState(GoRouterState state) =>
      WholesaleOrderRoute(id: state.pathParameters['id']!);

  WholesaleOrderRoute get _self => this as WholesaleOrderRoute;

  @override
  String get location => GoRouteData.$location(
    '/wholesale/orders/${Uri.encodeComponent(_self.id)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $sampleRequestRoute => GoRouteData.$route(
  path: '/wholesale/samples/:id',
  hasOverriddenOnExit: false,
  factory: $SampleRequestRoute._fromState,
);

mixin $SampleRequestRoute on GoRouteData {
  static SampleRequestRoute _fromState(GoRouterState state) =>
      SampleRequestRoute(id: state.pathParameters['id']!);

  SampleRequestRoute get _self => this as SampleRequestRoute;

  @override
  String get location => GoRouteData.$location(
    '/wholesale/samples/${Uri.encodeComponent(_self.id)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $inquiriesRoute => GoRouteData.$route(
  path: '/wholesale/inquiries',
  hasOverriddenOnExit: false,
  factory: $InquiriesRoute._fromState,
);

mixin $InquiriesRoute on GoRouteData {
  static InquiriesRoute _fromState(GoRouterState state) =>
      const InquiriesRoute();

  @override
  String get location => GoRouteData.$location('/wholesale/inquiries');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $inquiryRoute => GoRouteData.$route(
  path: '/wholesale/inquiries/:id',
  hasOverriddenOnExit: false,
  factory: $InquiryRoute._fromState,
);

mixin $InquiryRoute on GoRouteData {
  static InquiryRoute _fromState(GoRouterState state) =>
      InquiryRoute(id: state.pathParameters['id']!);

  InquiryRoute get _self => this as InquiryRoute;

  @override
  String get location => GoRouteData.$location(
    '/wholesale/inquiries/${Uri.encodeComponent(_self.id)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $wholesaleSettingsRoute => GoRouteData.$route(
  path: '/wholesale/settings',
  hasOverriddenOnExit: false,
  factory: $WholesaleSettingsRoute._fromState,
);

mixin $WholesaleSettingsRoute on GoRouteData {
  static WholesaleSettingsRoute _fromState(GoRouterState state) =>
      const WholesaleSettingsRoute();

  @override
  String get location => GoRouteData.$location('/wholesale/settings');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $wholesaleRoute => GoRouteData.$route(
  path: '/wholesale/:username',
  hasOverriddenOnExit: false,
  factory: $WholesaleRoute._fromState,
);

mixin $WholesaleRoute on GoRouteData {
  static WholesaleRoute _fromState(GoRouterState state) =>
      WholesaleRoute(username: state.pathParameters['username']!);

  WholesaleRoute get _self => this as WholesaleRoute;

  @override
  String get location => GoRouteData.$location(
    '/wholesale/${Uri.encodeComponent(_self.username)}',
  );

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $modelsRoute => GoRouteData.$route(
  path: '/models',
  hasOverriddenOnExit: false,
  factory: $ModelsRoute._fromState,
);

mixin $ModelsRoute on GoRouteData {
  static ModelsRoute _fromState(GoRouterState state) => const ModelsRoute();

  @override
  String get location => GoRouteData.$location('/models');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $modelEditRoute => GoRouteData.$route(
  path: '/models/edit',
  hasOverriddenOnExit: false,
  factory: $ModelEditRoute._fromState,
);

mixin $ModelEditRoute on GoRouteData {
  static ModelEditRoute _fromState(GoRouterState state) =>
      const ModelEditRoute();

  @override
  String get location => GoRouteData.$location('/models/edit');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $modelRoute => GoRouteData.$route(
  path: '/models/:username',
  hasOverriddenOnExit: false,
  factory: $ModelRoute._fromState,
);

mixin $ModelRoute on GoRouteData {
  static ModelRoute _fromState(GoRouterState state) =>
      ModelRoute(username: state.pathParameters['username']!);

  ModelRoute get _self => this as ModelRoute;

  @override
  String get location =>
      GoRouteData.$location('/models/${Uri.encodeComponent(_self.username)}');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}

RouteBase get $bookingsRoute => GoRouteData.$route(
  path: '/bookings',
  hasOverriddenOnExit: false,
  factory: $BookingsRoute._fromState,
);

mixin $BookingsRoute on GoRouteData {
  static BookingsRoute _fromState(GoRouterState state) => const BookingsRoute();

  @override
  String get location => GoRouteData.$location('/bookings');

  @override
  void go(BuildContext context) => context.go(location);

  @override
  Future<T?> push<T>(BuildContext context) => context.push<T>(location);

  @override
  void pushReplacement(BuildContext context) =>
      context.pushReplacement(location);

  @override
  void replace(BuildContext context) => context.replace(location);
}
