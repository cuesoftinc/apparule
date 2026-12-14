import 'dart:async';

import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/l10n/generated/app_localizations_ar.dart';
import 'package:apparule/l10n/generated/app_localizations_en.dart';
import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/locale_controller.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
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
final AppLocalizations _en = AppLocalizationsEn();

void main() {
  const noPhotos = Capabilities(uploadsImages: false);
  const noReelsOrLive = Capabilities(reels: false, live: false);
  const noVideo = Capabilities(uploadsVideo: false);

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
        expect(find.text(capability.unavailableTitle(_en)), findsOneWidget);
      });
    }
  });

  testWidgets('a part that is off says so in the chosen language', (
    tester,
  ) async {
    await bootAt(
      tester,
      '/create/reel',
      capabilitiesAre(
        Capabilities.fromJson(<String, dynamic>{Capability.reels.wire: false}),
      ),
    );
    unawaited(
      ProviderScope.containerOf(
        tester.element(find.byType(ApparuleApp)),
      ).read(localeControllerProvider.notifier).set('ar'),
    );
    await tester.pumpAndSettle();

    expect(find.text(Capability.reels.unavailableTitle(_en)), findsNothing);
    expect(
      find.text(Capability.reels.unavailableTitle(AppLocalizationsAr())),
      findsOneWidget,
    );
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

    testWidgets('an own story gone by the time it opens closes, photos off', (
      tester,
    ) async {
      // The designer has no story up: the own group opens empty.
      await bootAt(tester, '/stories/own', capabilitiesAre(noPhotos));
      expect(find.byType(OwnStoryScreen), findsNothing);
      expect(find.byType(StoryCreatorScreen), findsNothing);
      expect(
        find.text(Capability.uploadsImages.unavailableTitle(_en)),
        findsNothing,
      );
    });

    testWidgets('an own story gone by the time it opens opens the creator', (
      tester,
    ) async {
      await bootAt(tester, '/stories/own', capabilitiesAre(Capabilities.all));
      expect(find.byType(StoryCreatorScreen), findsOneWidget);
    });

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
  });

  group('the story camera', () {
    Future<void> open(
      WidgetTester tester,
      Capabilities known, {
      CameraServiceFake? camera,
    }) async {
      tester.view
        ..physicalSize = const Size(393, 852)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const StoryCreatorScreen(),
        storyRepository: StoryRepositoryFake(),
        cameraService: camera,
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

    testWidgets('has no Reel mode where clips are off', (tester) async {
      await open(tester, noVideo);
      expect(find.text('Reel'), findsNothing);
    });

    testWidgets('asks for no microphone where clips are off', (tester) async {
      final camera = _SoundCamera();
      await open(tester, noVideo, camera: camera);
      expect(camera.audio, <bool>[false]);
    });

    testWidgets('draws no camera tool that does nothing', (tester) async {
      await open(tester, Capabilities.all);
      for (final label in <String>['Flash', 'Timer', 'Effects', 'Look']) {
        expect(find.bySemanticsLabel(label), findsNothing, reason: label);
      }
      expect(find.bySemanticsLabel('Flip camera'), findsOneWidget);
      expect(find.bySemanticsLabel('Gallery'), findsOneWidget);
    });

    testWidgets('gallery, shutter and flip sit balanced on one line', (
      tester,
    ) async {
      await open(tester, Capabilities.all);
      final tile = tester.getRect(
        find
            .descendant(
              of: find.bySemanticsLabel('Gallery'),
              matching: find.byType(Container),
            )
            .first,
      );
      final flip = tester.getRect(find.bySemanticsLabel('Flip camera'));
      final width = tester.view.physicalSize.width;
      expect(tile.size, const Size(48, 48));
      expect(tile.center.dy, closeTo(flip.center.dy, 0.5));
      expect(tile.left, closeTo(width - flip.right, 0.5));
    });

    const videoHint = 'Tap for photo, hold for video · up to 15 s';

    testWidgets('says nothing about video where clips are off', (tester) async {
      await open(tester, noVideo);
      expect(find.text('Tap for photo'), findsOneWidget);
      expect(find.text(videoHint), findsNothing);
      expect(find.textContaining('0:15'), findsNothing);
    });

    bool recording(WidgetTester tester) => tester
        .widget<AppShutterButton>(find.byType(AppShutterButton))
        .recording;

    Future<TestGesture> hold(WidgetTester tester) async {
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppShutterButton)),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      return gesture;
    }

    testWidgets('a hold records nothing where clips are off', (tester) async {
      await open(tester, noVideo);
      final gesture = await hold(tester);
      expect(recording(tester), isFalse);
      await gesture.cancel();
      await tester.pump();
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
      expect(find.text('Needs Changes'), findsOneWidget);
      expect(find.text('Edit Ad'), findsNothing);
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

/// The camera fake, noting whether each start opened the microphone.
class _SoundCamera extends CameraServiceFake {
  final List<bool> audio = <bool>[];

  @override
  Future<void> initialize({
    bool audio = false,
    CameraFacing facing = CameraFacing.front,
    Object? owner,
  }) {
    this.audio.add(audio);
    return super.initialize(audio: audio, facing: facing, owner: owner);
  }
}
