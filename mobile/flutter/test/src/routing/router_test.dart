import 'package:apparule/src/core/data/session_ended.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/ads/presentation/ad_receipts_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_campaign_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_create_screen.dart';
import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_attendees_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_create_screen.dart';
import 'package:apparule/src/features/live_events/presentation/event_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_broadcast_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_screen.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_summary_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_viewer_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/guide_screen.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/messaging/presentation/chat_screen.dart';
import 'package:apparule/src/features/messaging/presentation/new_message_screen.dart';
import 'package:apparule/src/features/orders/presentation/order_thread_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/reels/presentation/reel_details_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_posting_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_record_screen.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import '../../helpers/open_create_chooser.dart';
import '../../helpers/reduced_motion.dart';
import '../adaptive/adaptive_helpers.dart';

/// The seeded account has answered the age question.
final String _temiAnswered = AgeConsentRepositoryFake.doneKeyFor(
  AuthRepositoryFake.seedSession.uid,
);

AuthRepositoryFake _signedIn() =>
    AuthRepositoryFake(initialSession: AuthRepositoryFake.seedSession);

void main() {
  group('auth redirect (mobile-implementation.md §5, live at the cutover)', () {
    testWidgets('unauthenticated boot gates every route behind /signin', (
      tester,
    ) async {
      await pumpBootedApp(tester);

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(AppShell), findsNothing);
    });

    testWidgets(
      'a FIRST sign-in on C1 meets the age step, then the feed (R3)',
      (
        tester,
      ) async {
        await pumpBootedApp(
          tester,
          reducedMotion: true,
          preferences: <String, Object>{_temiAnswered: false},
        );

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();

        expect(find.byType(AgeConsentScreen), findsOneWidget);
        expect(find.byType(SignInScreen), findsNothing);

        await tester.tap(find.text('I am 18 or older'));
        await tester.pump();
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
        // The body step follows the age step; Skip leaves it.
        await tester.tap(find.text('Skip'));
        await tester.pumpAndSettle();

        expect(find.byType(HomeScreen), findsOneWidget);
        expect(find.byType(AgeConsentScreen), findsNothing);
      },
    );

    testWidgets('a first sign-in past the age step lands on the feed (R3)', (
      tester,
    ) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        preferences: <String, Object>{_temiAnswered: true},
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(AgeConsentScreen), findsNothing);
    });

    testWidgets('a shared post link opened signed out opens that post after '
        'sign-in', (tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(tester);
      expect(find.byType(SignInScreen), findsOneWidget);

      routerOf(tester).go('/p/post-iyabo-agbada-royal');
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(PostDetailScreen), findsNothing);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('a shared post link survives the age step of a first '
        'sign-in', (tester) async {
      disableTestAnimations(tester);
      tester.view.physicalSize = const Size(390, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pumpBootedApp(
        tester,
        preferences: <String, Object>{_temiAnswered: false},
      );

      routerOf(tester).go('/p/post-iyabo-agbada-royal');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.byType(AgeConsentScreen), findsOneWidget);

      await tester.tap(find.text('I am 18 or older'));
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      // The body step follows the age step; Skip leaves it.
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.byType(PostDetailScreen), findsOneWidget);
      expect(find.byType(AgeConsentScreen), findsNothing);
    });

    testWidgets('a session the API ended signs a signed-in user out to C1', (
      tester,
    ) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
      );
      expect(find.byType(HomeScreen), findsOneWidget);

      ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      ).read(sessionEndedProvider.notifier).ended();
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
    });

    testWidgets('a plain sign-in with no link lands on the feed', (
      tester,
    ) async {
      await pumpBootedApp(tester, reducedMotion: true);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(PostDetailScreen), findsNothing);
    });

    testWidgets('the email steps stay reachable while signed out', (
      tester,
    ) async {
      await pumpBootedApp(tester);

      routerOf(tester).go(const EmailRequestRoute().location);
      await tester.pumpAndSettle();

      expect(find.byType(EmailRequestScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('a returning sign-in redirects straight into the tab shell', (
      tester,
    ) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        preferences: <String, Object>{},
      );

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('a restored account that has not answered meets the age '
        'step first', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
        preferences: <String, Object>{
          _temiAnswered: false,
        },
      );

      expect(find.byType(AgeConsentScreen), findsOneWidget);
      routerOf(tester).go(const HomeRoute().location);
      await tester.pumpAndSettle();
      expect(find.byType(AgeConsentScreen), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
    });

    testWidgets('an authenticated boot lands on the home feed', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
      );

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('a signed-in user never sees /signin', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
        preferences: <String, Object>{},
      );

      routerOf(tester).go(const SignInRoute().location);
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('sign-out re-evaluates the redirect back to /signin', (
      tester,
    ) async {
      final repository = _signedIn();
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: repository,
      );
      expect(find.byType(HomeScreen), findsOneWidget);

      await repository.signOut();
      await tester.pumpAndSettle();

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(AppShell), findsNothing);
    });
  });

  testWidgets('the five tabs navigate to their branch screens', (tester) async {
    useWindow(tester, const Size(393, 852));
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: _signedIn(),
      preferences: <String, Object>{'capture_guide_seen': true},
      overrides: <Override>[
        measureBodySurfaceProvider.overrideWithValue(
          (context, spec) => const SizedBox.expand(),
        ),
      ],
    );

    // Home is the initial branch.
    expect(find.byType(HomeScreen), findsOneWidget);

    // Tap each tab via its semantics label: the bar's tabs are icon-only
    // controls named per the named-control canon.
    Finder tab(String label) => find.descendant(
      of: find.byType(AppTabBar),
      matching: find.bySemanticsLabel(label),
    );

    await tester.tap(tab('Discover'));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreScreen), findsOneWidget);

    await tester.tap(tab('Measure'));
    await tester.pumpAndSettle();
    expect(find.byType(MeasureTabScreen), findsOneWidget);

    await tester.tap(tab('Reels'));
    // The Reels track repeats while the tab shows, so it never settles.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ReelsScreen), findsOneWidget);

    await tester.tap(tab('You'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    // Orders is a route inside the You branch, reached from You.
    routerOf(tester).go(const OrdersRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(OrdersScreen), findsOneWidget);
    expect(find.byType(AppTabBar), findsOneWidget);

    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('the old explore path lands on Discover', (tester) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: _signedIn(),
    );
    routerOf(tester).go(const LegacyExploreRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(ExploreScreen), findsOneWidget);
  });

  testWidgets('every pre-declared social route builds its screen', (
    tester,
  ) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: _signedIn(),
    );
    final routes = <(GoRouteData, Type)>[
      (const NewMessageRoute(), NewMessageScreen),
      (const ChatRoute(id: 'conv-obi'), ChatScreen),
      (const OrderThreadRoute(orderId: 'req-apr-1042'), OrderThreadScreen),
      (
        const StoryViewerRoute(username: 'sartoria.marchetti'),
        StoryViewerScreen,
      ),
      (const StoryCreatorRoute(), StoryCreatorScreen),
      (const ReelRecordRoute(), ReelRecordScreen),
      (const ReelDetailsRoute(), ReelDetailsScreen),
      (const ReelPostingRoute(), ReelPostingScreen),
      (const RunwaysRoute(), RunwaysScreen),
      (const GoLiveRoute(), GoLiveScreen),
      (const EventsRoute(), EventsScreen),
      (
        const EventAttendeesRoute(id: 'evt-bridal-runway'),
        EventAttendeesScreen,
      ),
      (
        const GoLiveBroadcastRoute(id: 'live-ifeoma-fittings'),
        GoLiveBroadcastScreen,
      ),
      (
        const GoLiveSummaryRoute(id: 'live-ifeoma-fittings'),
        GoLiveSummaryScreen,
      ),
      (const LiveViewerRoute(id: 'live-ifeoma-fittings'), LiveViewerScreen),
      (const EventCreateRoute(), EventCreateScreen),
      (const EventRoute(id: 'evt-bridal-runway'), EventScreen),
      (const FashionWeeksRoute(), FashionWeeksScreen),
      (const FashionWeekRoute(id: 'fw-afw-nigeria'), FashionWeekScreen),
      (const AdsManagerRoute(), AdsManagerScreen),
      (const AdsCreateRoute(), AdsCreateScreen),
      (const AdReceiptsRoute(), AdReceiptsScreen),
      (const AdsCampaignRoute(id: 'cmp-adaora-mermaid'), AdsCampaignScreen),
    ];
    final router = routerOf(tester);
    // Details and Posting open on a recording; without one they go back to
    // the camera.
    ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    ).read(reelDraftProvider.notifier).draft = const ReelDraft(
      poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
      caption: 'Studio day',
    );
    for (final (route, screen) in routes) {
      router.go(route.location);
      // A story plays on its own clock and closes at the end; stop before.
      if (screen == StoryViewerScreen) {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      } else {
        await tester.pumpAndSettle();
      }
      expect(
        find.byType(screen),
        findsOneWidget,
        reason: '${route.location} builds $screen',
      );
    }
  });

  group('C6 capture routing (mobile-implementation.md §10)', () {
    testWidgets('➕ opens the chooser; Take measurements → the guide on '
        'first run (no persisted flag)', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
      );

      await openCreateChooser(tester);
      await tester.tap(find.text('Take Measurements'));
      await tester.pumpAndSettle();

      expect(find.byType(CaptureGuideScreen), findsOneWidget);
      expect(find.byType(CaptureScreen), findsNothing);
    });

    testWidgets('/capture, /capture/guide, /capture/manual and /vault '
        'deep links resolve their screens', (tester) async {
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: _signedIn(),
      );
      final router = routerOf(tester)..go(const CaptureRoute().location);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CaptureScreen), findsOneWidget);

      router.go(const CaptureGuideRoute().location);
      await tester.pumpAndSettle();
      expect(find.byType(CaptureGuideScreen), findsOneWidget);

      router.go(const ManualEntryRoute().location);
      await tester.pumpAndSettle();
      expect(find.byType(ManualEntryScreen), findsOneWidget);

      router.go(const VaultRoute().location);
      await tester.pumpAndSettle();
      expect(find.byType(VaultScreen), findsOneWidget);
    });

    testWidgets('typed capture routes carry the §5 paths', (tester) async {
      expect(const CaptureRoute().location, '/capture');
      expect(const CaptureGuideRoute().location, '/capture/guide');
      expect(const ManualEntryRoute().location, '/capture/manual');
      expect(const VaultRoute().location, '/vault');
    });
  });
}
