import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/pump_app.dart';

/// Each surface a part reaches, driven with the part on and off: the test
/// fails when the surface stops reading its gate.
void main() {
  const noPhotos = Capabilities(uploadsImages: false);
  const noReelsOrLive = Capabilities(reels: false, live: false);

  Future<void> bootAt(
    WidgetTester tester,
    String path,
    Override report, {
    ViewerPersona persona = ViewerPersona.designer,
  }) async {
    tester.view
      ..physicalSize = const Size(393, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      viewerPersona: persona,
      reducedMotion: true,
      preferences: <String, Object>{
        'capture_guide_seen': true,
        'first_action_seen': true,
      },
      earningsRepository: EarningsRepositoryFake(
        viewer: persona.username,
        resolveDelay: Duration.zero,
      ),
      overrides: <Override>[report],
    );
    routerOf(tester).go(path);
    await tester.pumpAndSettle();
  }

  // The plus badge as drawn, not the flag that asks for it.
  Finder plusIn(Finder ring) => find.descendant(
    of: ring,
    matching: find.byWidgetPredicate(
      (w) =>
          w is CustomPaint &&
          w.painter.runtimeType.toString() == '_PlusPainter',
    ),
  );

  final ownRingFinder = find.byWidgetPredicate(
    (w) => w is StoryRing && w.kind == StoryRingKind.ownAdd,
  );

  StoryRing ownRing(WidgetTester tester) => tester
      .widgetList<StoryRing>(find.byType(StoryRing))
      .firstWhere((r) => r.kind == StoryRingKind.ownAdd);

  group('every gated route draws the quiet state where its part is off', () {
    const routes = <(String, Capability)>[
      ('/reels', Capability.reels),
      ('/create/reel', Capability.reels),
      ('/create/reel/details', Capability.reels),
      ('/create/reel/posting', Capability.reels),
      ('/live/s1', Capability.live),
      ('/live/go', Capability.live),
      ('/live/go/broadcast/s1', Capability.live),
      ('/create/post', Capability.uploadsImages),
      ('/create/story', Capability.uploadsImages),
      ('/ads/new', Capability.adsMedia),
      ('/ads/cmp-adaora-corset/edit', Capability.adsMedia),
    ];
    for (final (path, capability) in routes) {
      testWidgets('$path with ${capability.wire} off', (tester) async {
        await bootAt(
          tester,
          path,
          capabilitiesAre(
            Capabilities.fromJson(<String, dynamic>{capability.wire: false}),
          ),
        );
        expect(find.text(capability.unavailableTitle), findsOneWidget);
      });
    }
  });

  group('Your Story and the profile avatar agree', () {
    test(
      'no Your Story on Home where none can be made and none is up',
      () async {
        ProviderContainer container(Capabilities known, String viewer) {
          final c = ProviderContainer(
            overrides: <Override>[
              ...fakeRepositoryOverrides(
                persistenceService: InMemoryPersistenceService(),
                storyRepository: StoryRepositoryFake(viewer: viewer),
              ),
              capabilitiesAre(known),
            ],
          );
          addTearDown(c.dispose);
          return c;
        }

        Future<List<StoryTrayEntry>> own(
          Capabilities known,
          String viewer,
        ) async => (await container(known, viewer).read(
          homeStoryTrayProvider.future,
        )).where((e) => e.kind == StoryTrayKind.own).toList();

        final designer = ViewerPersona.designer.username;
        final shopper = ViewerPersona.shopper.username;
        expect(await own(Capabilities.all, designer), hasLength(1));
        expect(await own(noPhotos, designer), isEmpty);
        final up = await own(noPhotos, shopper);
        expect(up, hasLength(1));
        expect(up.single.hasStory, isTrue);
      },
    );

    testWidgets('Home draws Your Story without the plus where photos are off', (
      tester,
    ) async {
      await bootAt(
        tester,
        '/',
        capabilitiesAre(noPhotos),
        persona: ViewerPersona.shopper,
      );
      expect(ownRing(tester).addBadge, isFalse);
      expect(plusIn(ownRingFinder), findsNothing);
    });

    testWidgets('Home draws the plus where photos are on', (tester) async {
      await bootAt(
        tester,
        '/',
        capabilitiesAre(Capabilities.all),
        persona: ViewerPersona.shopper,
      );
      expect(ownRing(tester).addBadge, isTrue);
      expect(plusIn(ownRingFinder), findsOneWidget);
    });

    testWidgets(
      'the own avatar has no plus and is not a button, no grey ring',
      (tester) async {
        await bootAt(tester, '/profile', capabilitiesAre(noPhotos));
        final avatar = find.descendant(
          of: find.byType(ProfileHeader),
          matching: find.byType(StoryRing),
        );
        final ring = tester.widget<StoryRing>(avatar);
        expect(ring.kind, StoryRingKind.ownAdd);
        expect(ring.addBadge, isFalse);
        expect(ring.onPressed, isNull);
        expect(
          find.descendant(of: avatar, matching: find.byType(AppTapArea)),
          findsNothing,
        );
        expect(plusIn(avatar), findsNothing);
      },
    );

    testWidgets('with a story up and photos off the avatar opens it', (
      tester,
    ) async {
      await bootAt(
        tester,
        '/profile',
        capabilitiesAre(noPhotos),
        persona: ViewerPersona.shopper,
      );
      final avatar = find.descendant(
        of: find.byType(ProfileHeader),
        matching: find.byType(StoryRing),
      );
      expect(tester.widget<StoryRing>(avatar).addBadge, isFalse);
      await tester.tap(avatar);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(OwnStoryScreen), findsOneWidget);
    });

    testWidgets('the own avatar carries the plus where photos are on', (
      tester,
    ) async {
      await bootAt(tester, '/profile', capabilitiesAre(Capabilities.all));
      final ring = tester.widget<StoryRing>(
        find.descendant(
          of: find.byType(ProfileHeader),
          matching: find.byType(StoryRing),
        ),
      );
      expect(ring.addBadge, isTrue);
      expect(ring.onPressed, isNotNull);
      expect(
        plusIn(
          find.descendant(
            of: find.byType(ProfileHeader),
            matching: find.byType(StoryRing),
          ),
        ),
        findsOneWidget,
      );
    });
  });

  group('the profile', () {
    testWidgets('falls back to Looks when Reels go off under it', (
      tester,
    ) async {
      final report = ChangingCapabilities(CapabilityReport.everything);
      await bootAt(tester, '/profile', changingCapabilities(report));
      await tester.tap(
        find.descendant(
          of: find.byType(ProfileTabs),
          matching: find.bySemanticsLabel('Reels'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<ProfileTabs>(find.byType(ProfileTabs)).selected,
        ProfileTab.reels,
      );
      report.answer(
        const CapabilityReport(
          known: noReelsOrLive,
          confirmed: true,
          settled: true,
        ),
      );
      await tester.pumpAndSettle();
      final tabs = tester.widget<ProfileTabs>(find.byType(ProfileTabs));
      expect(tabs.selected, ProfileTab.looks);
      expect(tabs.tabs, isNot(contains(ProfileTab.reels)));
    });
  });

  group('Discover search', () {
    Future<List<String>> scopes(WidgetTester tester, Capabilities known) async {
      await bootAt(tester, '/discover', capabilitiesAre(known));
      await tester.enterText(find.byType(TextField), 'kaftan');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      return tester
          .widgetList<ChipRow>(find.byType(ChipRow))
          .firstWhere((c) => c.labels.contains('Top'))
          .labels;
    }

    testWidgets('offers no Reels or Live scope where they are off', (
      tester,
    ) async {
      final labels = await scopes(tester, noReelsOrLive);
      expect(labels, isNot(contains('Reels')));
      expect(labels, isNot(contains('Live')));
      expect(labels, contains('Looks'));
    });

    testWidgets('offers both where they are on', (tester) async {
      final labels = await scopes(tester, Capabilities.all);
      expect(labels, containsAll(<String>['Reels', 'Live']));
    });
  });

  group('the story camera', () {
    Future<void> open(WidgetTester tester, Capabilities known) async {
      tester.view
        ..physicalSize = const Size(393, 852)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const StoryCreatorScreen(),
        storyRepository: StoryRepositoryFake(),
        overrides: <Override>[capabilitiesAre(known)],
      );
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('has no Reel mode where Reels are off', (tester) async {
      await open(tester, noReelsOrLive);
      expect(find.text('Story'), findsWidgets);
      expect(find.text('Reel'), findsNothing);
    });

    testWidgets('has the Reel mode where Reels are on', (tester) async {
      await open(tester, Capabilities.all);
      expect(find.text('Reel'), findsOneWidget);
    });
  });

  group('the create chooser', () {
    Future<void> open(WidgetTester tester, Capabilities known) async {
      await tester.pumpApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(showCreateChooser(context)),
            child: const Text('open'),
          ),
        ),
        overrides: <Override>[capabilitiesAre(known)],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('offers no outfit post where photos are off', (tester) async {
      await open(tester, noPhotos);
      expect(find.text('Post an Outfit'), findsNothing);
    });

    testWidgets('offers the outfit post where photos are on', (tester) async {
      await open(tester, Capabilities.all);
      expect(find.text('Post an Outfit'), findsOneWidget);
    });
  });

  group('ads', () {
    testWidgets('a rejected ad offers no Edit Ad where ads are off', (
      tester,
    ) async {
      await bootAt(
        tester,
        '/ads/cmp-adaora-corset/review',
        capabilitiesAre(const Capabilities(adsMedia: false)),
      );
      expect(find.text('Needs changes'), findsOneWidget);
      expect(find.text('Edit Ad'), findsNothing);
    });

    testWidgets('a rejected ad offers Edit Ad where ads are on', (
      tester,
    ) async {
      await bootAt(
        tester,
        '/ads/cmp-adaora-corset/review',
        capabilitiesAre(Capabilities.all),
      );
      expect(find.text('Edit Ad'), findsOneWidget);
    });

    testWidgets('the ads manager starts no campaign where ads are off', (
      tester,
    ) async {
      await bootAt(
        tester,
        '/ads',
        capabilitiesAre(const Capabilities(adsMedia: false)),
      );
      expect(find.text('Your Campaigns'), findsOneWidget);
      expect(find.text('New Campaign'), findsNothing);
    });
  });
}
