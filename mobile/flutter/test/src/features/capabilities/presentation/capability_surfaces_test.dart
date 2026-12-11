import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/pump_app.dart';

const Capabilities _off = Capabilities(reels: false, live: false);

ProviderContainer _container(
  Capabilities known, {
  NotificationRepository? notifications,
}) {
  final container = ProviderContainer(
    overrides: <Override>[
      ...fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        notificationRepository: notifications,
      ),
      capabilitiesAre(known),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

class _WithLiveStart extends NotificationRepositoryFake {
  @override
  Future<List<AppNotification>> notifications() async => <AppNotification>[
    AppNotification(
      id: 'n-live',
      kind: NotificationKind.liveStarted,
      payloadRef: 'live-1',
      text: 'went live',
      actorUsername: 'iyabo',
      createdAt: DateTime(2026, 12, 7),
    ),
    AppNotification(
      id: 'n-follow',
      kind: NotificationKind.follow,
      payloadRef: 'iyabo',
      text: 'followed you',
      actorUsername: 'iyabo',
      createdAt: DateTime(2026, 12, 7),
      readAt: DateTime(2026, 12, 7),
    ),
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  group('the shell follows the server', () {
    test('Reels leaves the tab bar, the rail and the profile tabs', () {
      final off = _container(_off);
      expect(off.read(shellTabsProvider), isNot(contains(AppTab.reels)));
      expect(off.read(shellTabsProvider), hasLength(4));
      expect(
        off.read(railDestinationsProvider),
        isNot(contains(AdaptiveDestination.reels)),
      );
      expect(off.read(profileTabsProvider), isNot(contains(ProfileTab.reels)));

      final on = _container(Capabilities.all);
      expect(on.read(shellTabsProvider), AppTab.values);
      expect(on.read(railDestinationsProvider), AdaptiveDestination.values);
      // Shop joins only a profile whose designer has a store connected.
      expect(
        on.read(profileTabsProvider),
        ProfileTab.values.where((tab) => tab != ProfileTab.shop),
      );
    });

    testWidgets('the iOS pill closes up around four tabs and stays centred', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Align(
          alignment: Alignment.bottomCenter,
          child: AppTabBar(
            active: AppTab.home,
            tabs: const <AppTab>[
              AppTab.home,
              AppTab.discover,
              AppTab.measure,
              AppTab.you,
            ],
            onSelect: (_) {},
            platform: AppPlatform.ios,
          ),
        ),
      );
      expect(find.bySemanticsLabel('Reels'), findsNothing);
      expect(find.bySemanticsLabel('Measure'), findsOneWidget);
      final pill = tester.getRect(
        find
            .ancestor(
              of: find.bySemanticsLabel('Home'),
              matching: find.byType(SizedBox),
            )
            .first,
      );
      expect(
        pill.width,
        2 * AppLayoutTokens.barInset +
            4 * (AppSpaceTokens.s64 + AppSpaceTokens.s8),
      );
      expect(pill.center.dx, closeTo(393 / 2, 0.5));
    });

    testWidgets('the iPad rail closes up around seven items', (tester) async {
      tester.view.physicalSize = const Size(744, 1133);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Align(
          alignment: Alignment.centerLeft,
          child: AppSideRail(
            active: AdaptiveDestination.home,
            items: <AdaptiveDestination>[
              for (final item in AdaptiveDestination.values)
                if (item != AdaptiveDestination.reels) item,
            ],
            onSelect: (_) {},
            platform: AppPlatform.ios,
          ),
        ),
      );
      expect(find.bySemanticsLabel('Reels'), findsNothing);
      expect(AppSideRail.heightFor(8), AppSideRail.height);
      expect(AppSideRail.heightFor(7), AppSideRail.height - 56);
    });
  });

  group('live leaves every list', () {
    test('no LIVE ring in the story tray', () async {
      final on = await _container(
        Capabilities.all,
      ).read(homeStoryTrayProvider.future);
      expect(on.any((e) => e.kind == StoryTrayKind.live), isTrue);
      final off = await _container(_off).read(homeStoryTrayProvider.future);
      expect(off.any((e) => e.kind == StoryTrayKind.live), isFalse);
      expect(off.length, on.where((e) => e.kind != StoryTrayKind.live).length);
    });

    test('no live or upcoming tile on Discover or Runways', () async {
      bool liveOrUpcoming(LiveState s) =>
          s == LiveState.live || s == LiveState.upcoming;
      final on = _container(Capabilities.all);
      final off = _container(_off);
      final railOn = await on.read(runwayRailProvider.future);
      expect(railOn.any((c) => c.kind == RunwayKind.live), isTrue);
      final railOff = await off.read(runwayRailProvider.future);
      expect(
        railOff.any((c) => !c.isEvent && c.kind != RunwayKind.replay),
        isFalse,
      );
      final runwaysOn = await on.read(runwaysProvider.future);
      expect(runwaysOn.streams.any((s) => liveOrUpcoming(s.state)), isTrue);
      final runwaysOff = await off.read(runwaysProvider.future);
      expect(runwaysOff.streams.any((s) => liveOrUpcoming(s.state)), isFalse);
    });

    test('no live-start notification, and it never dots the bell', () async {
      final on = _container(Capabilities.all, notifications: _WithLiveStart());
      expect(
        (await on.read(
          notificationsViewModelProvider.future,
        )).map((n) => n.kind),
        contains(NotificationKind.liveStarted),
      );
      expect(await on.read(homeUnreadNotificationsProvider.future), isTrue);
      final off = _container(_off, notifications: _WithLiveStart());
      expect(
        (await off.read(
          notificationsViewModelProvider.future,
        )).map((n) => n.kind),
        <NotificationKind>[NotificationKind.follow],
      );
      expect(await off.read(homeUnreadNotificationsProvider.future), isFalse);
    });
  });

  group('Reels leave the feed', () {
    test('no Reel card where the deployment runs no Reels', () async {
      bool reel(FeedItem i) =>
          i is FeedReelItem || (i is FeedSponsoredItem && i.reel != null);
      final on = await _container(
        Capabilities.all,
      ).read(homeFeedListProvider(FeedTab.forYou).future);
      expect(on.items.any(reel), isTrue);
      final off = await _container(
        _off,
      ).read(homeFeedListProvider(FeedTab.forYou).future);
      expect(off.items.any(reel), isFalse);
      expect(off.items, isNotEmpty);
    });
  });

  group('the Create menu offers only what the server takes', () {
    Future<void> open(
      WidgetTester tester,
      Override report, {
      bool settle = true,
    }) async {
      await tester.pumpApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCreateMenu(context),
            child: const Text('open'),
          ),
        ),
        overrides: <Override>[report],
        viewerPersona: ViewerPersona.designer,
        earningsRepository: EarningsRepositoryFake(
          viewer: ViewerPersona.designer.username,
          resolveDelay: Duration.zero,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('a designer gets Reel and Go Live where both are on', (
      tester,
    ) async {
      await open(tester, capabilitiesAre(Capabilities.all));
      expect(find.text('Look'), findsOneWidget);
      expect(find.text('Reel'), findsOneWidget);
      expect(find.text('Go Live'), findsOneWidget);
    });

    testWidgets('no Reel and no Go Live with both off', (tester) async {
      await open(tester, capabilitiesAre(_off));
      expect(find.text('Story'), findsOneWidget);
      expect(find.text('Look'), findsOneWidget);
      expect(find.text('Reel'), findsNothing);
      expect(find.text('Go Live'), findsNothing);
    });

    testWidgets('while the read runs it offers nothing and says nothing', (
      tester,
    ) async {
      await open(
        tester,
        capabilitiesAre(Capabilities.all, confirmed: false, settled: false),
        settle: false,
      );
      expect(find.text('Story'), findsNothing);
      expect(find.text('Go Live'), findsNothing);
      expect(find.text('Photo uploads aren’t available yet'), findsNothing);
      expect(find.byType(Skeleton), findsWidgets);
    });

    testWidgets('while Try Again reads it waits again, never a stale retry', (
      tester,
    ) async {
      await open(
        tester,
        capabilitiesAre(Capabilities.all, confirmed: false, reading: true),
        settle: false,
      );
      expect(find.text('Story'), findsNothing);
      expect(find.text('Couldn’t reach Apparule'), findsNothing);
      expect(find.text('Photo uploads aren’t available yet'), findsNothing);
      expect(find.byType(Skeleton), findsWidgets);
    });

    for (final (name, known) in <(String, Capabilities?)>[
      ('the answer kept from the last run', Capabilities.all),
      ('nothing kept', null),
    ]) {
      testWidgets('a failed read with $name offers Try Again, never a false '
          'off', (tester) async {
        await open(tester, capabilitiesAre(known, confirmed: false));
        expect(find.text('Story'), findsNothing);
        expect(find.text('Photo uploads aren’t available yet'), findsNothing);
        expect(find.text('Couldn’t reach Apparule'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
      });
    }

    testWidgets('says photo uploads are off only when the server says so', (
      tester,
    ) async {
      await open(
        tester,
        capabilitiesAre(
          const Capabilities(uploadsImages: false, reels: false, live: false),
        ),
      );
      expect(find.text('Photo uploads aren’t available yet'), findsOneWidget);
      expect(find.text('Couldn’t reach Apparule'), findsNothing);
    });
  });
}
