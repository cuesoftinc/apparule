import 'dart:async';

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/upload_slot.dart';
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// Every upload that meets the safety check while it starts after a quiet
/// spell (ruling C50) says so in words, on the phone and both iPad windows:
/// the story and the Reel posting card, and the line beside the ad creative
/// slot. Each shows the photo being posted beside the line, and on an iPad
/// window the page fills the screen (C84).
const List<({String name, Size size})> _windows = <({String name, Size size})>[
  (name: 'phone', size: Size(393, 852)),
  (name: 'iPad 744', size: Size(744, 1133)),
  (name: 'iPad wide', size: Size(1133, 744)),
];

const String _postingLine = 'Starting the safety check, up to four minutes';

Future<void> _frames(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The ad creative waits on the safety check as it starts and never ends.
class _StartingAds extends AdsRepositoryFake {
  _StartingAds() : super(viewer: ViewerPersona.designer.username);

  @override
  Future<String> uploadCreative(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) {
    onProgress?.call(1);
    onSafetyCheckStarting?.call();
    return Completer<String>().future;
  }
}

void _test(
  String name,
  Future<void> Function(WidgetTester) body, {
  TargetPlatform platform = TargetPlatform.iOS,
}) {
  testWidgets(name, (tester) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  for (final window in _windows) {
    group('at ${window.name}', () {
      _test('a story posting says the safety check is starting', (
        tester,
      ) async {
        useWindow(tester, window.size);
        await pumpBootedApp(
          tester,
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
          storyRepository: StoryRepositoryFake(states: 'post-safety-starting'),
          cameraService: CameraServiceFake(),
          settle: false,
          preferences: <String, Object>{'capture_guide_seen': true},
        );
        await _frames(tester, 8);
        routerOf(tester).go('/create/story');
        await _frames(tester);
        await tester.tap(find.bySemanticsLabel('Take photo'));
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        await tester.tap(find.bySemanticsLabel('Post story'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Posting'), findsOneWidget);
        expect(find.text(_postingLine), findsOneWidget);
        expect(find.textContaining('Uploading'), findsNothing);
        // The photo being posted is drawn, not an empty placeholder.
        expect(
          tester.widgetList<AppPhoto>(find.byType(AppPhoto)).first.image,
          isNotNull,
        );
        expect(tester.takeException(), isNull);
        if (window.name != 'phone') await expectWholeScreen(tester);
        await tester.pumpWidget(const SizedBox());
      });

      _test('a Reel posting says the safety check is starting', (tester) async {
        useWindow(tester, window.size);
        await pumpBootedApp(
          tester,
          reducedMotion: true,
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
          reelRepository: ReelRepositoryFake(
            viewer: ViewerPersona.designer.username,
            postStates: 'post-safety-starting',
          ),
          viewerPersona: ViewerPersona.designer,
          preferences: <String, Object>{'capture_guide_seen': true},
        );
        // Posting opens on a recorded Reel; with nothing to post it goes back.
        ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp).first),
        ).read(reelDraftProvider.notifier).draft = const ReelDraft(
          poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
          caption: 'Studio day',
        );
        routerOf(tester).go('/create/reel/posting');
        await _frames(tester);
        expect(find.text('Posting'), findsOneWidget);
        expect(find.text(_postingLine), findsOneWidget);
        expect(find.textContaining('Uploading'), findsNothing);
        expect(tester.takeException(), isNull);
        if (window.name != 'phone') await expectWholeScreen(tester);
      });

      _test(
        'an ad creative says the safety check is starting',
        (tester) async {
          useWindow(tester, window.size);
          await pumpBootedApp(
            tester,
            authRepository: AuthRepositoryFake(
              initialSession: AuthRepositoryFake.seedSession,
            ),
            viewerPersona: ViewerPersona.designer,
            reducedMotion: true,
            preferences: <String, Object>{'capture_guide_seen': true},
            adsRepository: _StartingAds(),
            earningsRepository: EarningsRepositoryFake(
              viewer: ViewerPersona.designer.username,
              resolveDelay: Duration.zero,
            ),
          );
          routerOf(tester).go('/ads/new');
          await tester.pumpAndSettle();
          await tester.tap(find.text('Story'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add Photo'));
          await _frames(tester);
          // The slot shows the photo only, so the line beside it says it.
          expect(find.text(_postingLine), findsOneWidget);
          expect(
            find.bySemanticsLabel('Starting Safety Check'),
            findsOneWidget,
          );
          expect(find.textContaining('Uploading'), findsNothing);
          expect(
            tester.widget<UploadSlot>(find.byType(UploadSlot)).image,
            isNotNull,
          );
          expect(tester.takeException(), isNull);
          if (window.name != 'phone') await expectWholeScreen(tester);
          // iOS sells no promotion, so only Android opens this screen.
        },
        platform: TargetPlatform.android,
      );
    });
  }
}
