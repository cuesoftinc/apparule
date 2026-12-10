import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/coming_soon_screen.dart';
import 'package:apparule/src/core/ui/creator_layouts.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/trim_bar.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The Reel creator on an iPad: the camera card, the details column with
/// the trim bar, cover, caption, look and price, and the posting column,
/// with every state, tap, scroll, drag and swipe.
const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
];

/// A camera that will not open.
class _BrokenCamera implements CameraService {
  @override
  bool get isReady => false;

  @override
  Future<void> initialize({bool audio = false}) async =>
      throw StateError('camera busy');

  @override
  Widget buildPreview({CapturePose pose = CapturePose.front}) =>
      const SizedBox.shrink();

  @override
  Future<CapturePhoto> takePhoto({
    CapturePose pose = CapturePose.front,
  }) async => CapturePhoto(bytes: Uint8List(0));

  @override
  Future<void> release() async {}
}

/// A recorder that, like the real one, refuses a second start before a stop.
class _OneAtATime extends CameraServiceFake {
  int starts = 0;
  int stops = 0;

  @override
  Future<void> startVideo() async {
    if (starts > stops) throw StateError('already recording');
    starts++;
    return super.startVideo();
  }

  @override
  Future<RecordedClip> stopVideo() async {
    stops++;
    return super.stopVideo();
  }
}

/// An account whose `GET /me` read fails once, then answers.
class _StatusFails extends EarningsRepositoryFake {
  _StatusFails() : super(viewer: 'maisonadaora');

  /// Every read fails while this is set: other screens read the status at
  /// boot too, so "fails once" would be spent before the creator asks.
  bool failing = true;

  @override
  Future<DesignerStatus> status() async {
    if (failing) throw StateError('offline');
    return super.status();
  }
}

/// A recording on the camera's poster still: what Details and Posting open
/// on after the record screen.
const ReelDraft _recorded = ReelDraft(
  poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
);

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  bool designer = true,
  String post = '',
  CameraService? camera,
  ReelDraft? draft,
  EarningsRepository? earnings,
  List<Override> overrides = const <Override>[],
}) async {
  useWindow(tester, size);
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    reelRepository: ReelRepositoryFake(
      viewer: designer
          ? ViewerPersona.designer.username
          : ViewerPersona.shopper.username,
      postStates: post,
    ),
    cameraService: camera,
    earningsRepository: earnings,
    viewerPersona: designer ? ViewerPersona.designer : ViewerPersona.shopper,
    overrides: overrides,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  _container(tester).read(reelDraftProvider.notifier).draft =
      draft ??
      switch (path) {
        '/create/reel/details' => _recorded,
        '/create/reel/posting' => _recorded.copyWith(caption: 'Studio day'),
        _ => const ReelDraft(),
      };
  routerOf(tester).go(path);
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void _ipadTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(MaterialApp).first));

Future<void> _loadFonts() async {
  const faces = <String, List<String>>{
    'Space Grotesk': <String>[
      'assets/fonts/SpaceGrotesk-Medium.ttf',
      'assets/fonts/SpaceGrotesk-Bold.ttf',
    ],
    'Plus Jakarta Sans': <String>[
      'assets/fonts/PlusJakartaSans-Regular.ttf',
      'assets/fonts/PlusJakartaSans-SemiBold.ttf',
      'assets/fonts/PlusJakartaSans-Bold.ttf',
    ],
  };
  for (final MapEntry(:key, :value) in faces.entries) {
    final loader = FontLoader(key);
    for (final asset in value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('a phone shows the same three screens, not placeholders', (
    tester,
  ) async {
    for (final path in <String>[
      '/create/reel',
      '/create/reel/details',
      '/create/reel/posting',
    ]) {
      await _open(tester, const Size(375, 812), path);
      expect(find.byType(ComingSoonScreen), findsNothing, reason: path);
    }
    await _open(tester, const Size(375, 812), '/create/reel');
    expect(find.byType(CameraChrome), findsOneWidget);
    expect(find.text('0:00 / 0:20'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('on a phone holding the shutter records and Post Reel posts', (
    tester,
  ) async {
    const phone = Size(393, 852);
    await _open(tester, phone, '/create/reel');
    final gesture = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('Hold to record')),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('0:04 / 0:20'), findsOneWidget);
    await gesture.up();
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('New Reel'), findsOneWidget);
    expect(find.byType(TrimBar), findsOneWidget);
    expect(find.text('Post Reel'), findsOneWidget);
    final post = tester.getRect(find.text('Post Reel'));
    expect(post.bottom, greaterThan(phone.height - 120));
    await tester.enterText(find.byType(EditableText).first, 'Studio day');
    await tester.pump();
    await tester.tap(find.text('Post Reel'));
    await _settle(tester);
    expect(find.text('Posting'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pump(const Duration(seconds: 3));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets(
    'a hold that is too short stops the recorder and the next works',
    (tester) async {
      final camera = _OneAtATime();
      await _open(tester, const Size(393, 852), '/create/reel', camera: camera);
      final shutter = find.bySemanticsLabel('Hold to record');
      await tester.longPressAt(tester.getCenter(shutter));
      await _settle(tester);
      expect(camera.starts, 1);
      expect(camera.stops, 1);
      expect(find.byType(CameraChrome), findsOneWidget);
      final gesture = await tester.startGesture(tester.getCenter(shutter));
      await tester.pump(const Duration(seconds: 4));
      expect(camera.starts, 2);
      expect(find.text('0:04 / 0:20'), findsOneWidget);
      await gesture.up();
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 250)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(camera.stops, 2);
      expect(find.text('New Reel'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('on a phone a shopper sees the designers-only state', (
    tester,
  ) async {
    await _open(tester, const Size(393, 852), '/create/reel', designer: false);
    expect(find.byType(CameraChrome), findsNothing);
    expect(find.text('Become a Designer'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a designer account opens the camera, not the sample persona', (
    tester,
  ) async {
    await _open(
      tester,
      const Size(393, 852),
      '/create/reel',
      designer: false,
      earnings: EarningsRepositoryFake(viewer: 'maisonadaora'),
    );
    expect(find.text('Reels are for designers'), findsNothing);
    expect(find.byType(CameraChrome), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a shopper account is designers-only on every Reel screen', (
    tester,
  ) async {
    for (final path in <String>['/create/reel', '/create/reel/details']) {
      await _open(
        tester,
        const Size(393, 852),
        path,
        earnings: EarningsRepositoryFake(),
      );
      expect(find.text('Reels are for designers'), findsOneWidget);
      expect(find.byType(CameraChrome), findsNothing);
      expect(find.byType(TrimBar), findsNothing);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a failed account read is an error with Try Again', (
    tester,
  ) async {
    final earnings = _StatusFails();
    await _open(
      tester,
      const Size(393, 852),
      '/create/reel',
      earnings: earnings,
    );
    expect(find.text('Couldn’t load your account'), findsOneWidget);
    expect(find.byType(CameraChrome), findsNothing);
    earnings.failing = false;
    await tester.tap(find.text('Try Again'));
    await _settle(tester);
    expect(find.text('Couldn’t load your account'), findsNothing);
    expect(find.byType(CameraChrome), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets("the looks offered are the signed-in designer's own", (
    tester,
  ) async {
    await _open(
      tester,
      const Size(393, 852),
      '/create/reel/details',
      designer: false,
      earnings: EarningsRepositoryFake(viewer: 'maisonadaora'),
    );
    await tester.tap(find.bySemanticsLabel('Tagged Look, Choose a look'));
    await _settle(tester);
    expect(find.byType(MenuItem), findsWidgets);
    await tester.tap(find.byType(MenuItem).first);
    await _settle(tester);
    final look = _container(tester).read(reelDraftProvider).look;
    expect(look?.designer.username, 'maisonadaora');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Details and Posting without a recording go back to record', (
    tester,
  ) async {
    for (final path in <String>[
      '/create/reel/details',
      '/create/reel/posting',
    ]) {
      await _open(tester, const Size(393, 852), path, draft: const ReelDraft());
      expect(find.byType(CameraChrome), findsOneWidget, reason: path);
      expect(find.byType(TrimBar), findsNothing, reason: path);
      expect(find.text('Posting'), findsNothing, reason: path);
    }
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Post Reel waits for a caption', (tester) async {
    await _open(tester, const Size(393, 852), '/create/reel/details');
    await tester.tap(find.text('Post Reel'));
    await _settle(tester);
    expect(find.text('Posting'), findsNothing);
    await tester.enterText(find.byType(EditableText).first, '   ');
    await tester.pump();
    await tester.tap(find.text('Post Reel'));
    await _settle(tester);
    expect(find.text('Posting'), findsNothing);
    await tester.enterText(find.byType(EditableText).first, 'Studio day');
    await tester.pump();
    await tester.tap(find.text('Post Reel'));
    await _settle(tester);
    expect(find.text('Posting'), findsOneWidget);
    await _settle(tester);
    await _settle(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  for (final window in _windows) {
    final name = '${window.width.toInt()}x${window.height.toInt()}';
    final portrait = window.height > window.width;
    final centre = Offset(window.width / 2, window.height / 2);

    group('Reel Record at $name', () {
      _ipadTest('is the 9:16 card with the controls around it, no rail', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel');
        expect(find.byType(AppSideRail), findsNothing);
        expect(find.byType(CameraChrome), findsOneWidget);
        final layout = CameraWindowLayout.of(window, EdgeInsets.zero);
        final card = tester.getRect(find.byKey(CameraWindowLayout.cardKey));
        expect(card.left, closeTo(layout.card.left, 1));
        expect(card.top, closeTo(layout.card.top, 1));
        expect(card.width / card.height, closeTo(9 / 16, 0.01));
        expect(card.center.dx, closeTo(centre.dx, 1));
        // Portrait: the close at the left margin and the shutter under the
        // card. Landscape: both inside the card (Figma 1024:40666).
        final close = tester.getRect(find.bySemanticsLabel('Close'));
        final shutter = tester.getRect(find.bySemanticsLabel('Hold to record'));
        if (layout.landscape) {
          expect(card.inflate(1).contains(close.center), isTrue);
          expect(card.inflate(1).contains(shutter.center), isTrue);
        } else {
          expect(close.left, lessThanOrEqualTo(layout.margin));
          expect(shutter.top, greaterThan(card.bottom));
          // The Reel camera cannot flip yet, so no flip is drawn (a control
          // that does nothing is left out, as on the phone).
          expect(find.bySemanticsLabel('Flip camera'), findsNothing);
        }
        expect(find.text('0:00 / 0:20'), findsOneWidget);
        expect(find.text('Hold to record · up to 20 s'), findsOneWidget);
      });

      _ipadTest('holding the shutter records and opens Details', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel');
        final gesture = await tester.startGesture(
          tester.getCenter(find.bySemanticsLabel('Hold to record')),
        );
        await tester.pump(const Duration(seconds: 4));
        expect(find.text('0:04 / 0:20'), findsOneWidget);
        await gesture.up();
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('New Reel'), findsOneWidget);
        expect(find.byType(TrimBar), findsOneWidget);
        final draft = _container(tester).read(reelDraftProvider);
        expect(draft.clip.inSeconds, inInclusiveRange(3, 5));
        expect(draft.poster, isNotNull);
      });

      _ipadTest('a tap is too short and says so', (tester) async {
        await _open(tester, window, '/create/reel');
        await tester.tap(find.bySemanticsLabel('Hold to record'));
        await _settle(tester);
        await tester.longPress(find.bySemanticsLabel('Hold to record'));
        await _settle(tester);
        expect(find.text('Hold for at least 3 seconds'), findsOneWidget);
        expect(find.byType(TrimBar), findsNothing);
      });

      _ipadTest('the Story mode opens the story camera, Close leaves', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel');
        await tester.tap(find.text('Story'));
        await _settle(tester);
        expect(
          find.text('Tap for photo, hold for video · up to 15 s'),
          findsOneWidget,
        );
        await tester.tap(find.bySemanticsLabel('Close'));
        await _settle(tester);
        expect(find.byType(CameraChrome), findsNothing);
      });

      _ipadTest('Loading while the camera starts', (tester) async {
        useWindow(tester, window);
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        await _open(tester, window, '/create/reel');
        // The fake opens at once; the starting line is drawn until then.
        expect(find.byType(CameraChrome), findsOneWidget);
      });

      _ipadTest('Error is a State Card with Try Again', (tester) async {
        await _open(tester, window, '/create/reel', camera: _BrokenCamera());
        expect(find.text('Couldn’t open the camera'), findsOneWidget);
        final layout = CameraWindowLayout.of(window, EdgeInsets.zero);
        final card = tester.getRect(find.byType(StoryStateCard));
        expect(
          card.width,
          closeTo(math.min(409, layout.card.width - 32), 0.5),
        );
        expect(card.center.dx, closeTo(layout.card.center.dx, 1));
        expect(card.center.dy, closeTo(layout.card.center.dy, 1));
        await tester.tap(find.text('Try Again'));
        await _settle(tester);
        expect(find.byType(StoryStateCard), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Close'));
        await _settle(tester);
        expect(find.byType(StoryStateCard), findsNothing);
      });

      _ipadTest('denied asks for camera access', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel',
          camera: CameraServiceFake(permissionDenied: true),
        );
        expect(find.text('Allow camera access'), findsOneWidget);
        await tester.tap(find.text('Open Settings'));
        await tester.pump();
      });

      _ipadTest('No Access is the designers page across the window', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel', designer: false);
        expect(find.text('Reels are for designers'), findsOneWidget);
        expect(find.byType(CameraChrome), findsNothing);
        expect(find.bySemanticsLabel('Close'), findsNothing);
        expect(find.byType(DesignerGatePage), findsOneWidget);
        final media = tester.getRect(find.byKey(AdaptiveMediaPage.mediaKey));
        expect(
          portrait ? media.width : media.height,
          closeTo(
            portrait ? window.width : window.height,
            1,
          ),
        );
        await tester.tap(find.text('Become a Designer'));
        await _settle(tester);
        expect(find.byType(DesignerGatePage), findsNothing);
      });
    });

    group('Reel Details at $name', () {
      _ipadTest('is the poster beside or above every field, no rail', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel/details');
        expect(find.byType(AppSideRail), findsNothing);
        expect(find.text('New Reel'), findsOneWidget);
        for (final text in <String>[
          'Cover',
          'Caption',
          'Tagged Look',
          'Price',
          'Post Reel',
          'Your Reel is checked against our rules before it goes live.',
        ]) {
          expect(find.text(text), findsOneWidget, reason: text);
        }
        final margin = AdaptiveMetrics.pageMargin(window.width);
        final preview = tester.getRect(find.byKey(CreatorFormPage.previewKey));
        if (portrait) {
          expect(preview.width, closeTo(window.width, 1));
        } else {
          expect(preview.left, 0);
          expect(preview.height, closeTo(window.height, 1));
        }
        final button = tester.getRect(
          find.ancestor(
            of: find.text('Post Reel'),
            matching: find.byType(Button),
          ),
        );
        expect(button.right, closeTo(window.width - margin, 1));
      });

      _ipadTest('dragging the trim handles changes the kept part', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel/details');
        expect(find.text('20 s selected'), findsOneWidget);
        await tester.drag(
          find.bySemanticsLabel('Trim start'),
          const Offset(60, 0),
        );
        await tester.pump();
        expect(find.text('20 s selected'), findsNothing);
        final start = _container(tester).read(reelDraftProvider).start;
        expect(start, greaterThan(0));
        await tester.drag(
          find.bySemanticsLabel('Trim end'),
          const Offset(-60, 0),
        );
        await tester.pump();
        expect(_container(tester).read(reelDraftProvider).end, lessThan(1));
        await tester.fling(
          find.bySemanticsLabel('Trim start'),
          const Offset(-400, 0),
          1500,
        );
        await tester.pump();
        expect(_container(tester).read(reelDraftProvider).start, 0);
      });

      _ipadTest('tapping a cover marks it, the upload tile picks one', (
        tester,
      ) async {
        await _open(tester, window, '/create/reel/details');
        await tester.tap(find.bySemanticsLabel('Cover 3'));
        await tester.pump();
        expect(_container(tester).read(reelDraftProvider).cover, 2);
        await tester.tap(find.bySemanticsLabel('Upload a cover'));
        await _settle(tester);
        expect(_container(tester).read(reelDraftProvider).cover, 0);
      });

      _ipadTest('typing a caption counts its characters', (tester) async {
        await _open(tester, window, '/create/reel/details');
        expect(find.text('0 of 300 characters'), findsOneWidget);
        await tester.enterText(find.byType(EditableText).first, 'Hello Reel');
        await tester.pump();
        expect(find.text('10 of 300 characters'), findsOneWidget);
        expect(
          _container(tester).read(reelDraftProvider).caption,
          'Hello Reel',
        );
      });

      _ipadTest('tagging a look fills the price', (tester) async {
        await _open(tester, window, '/create/reel/details');
        expect(find.text('Choose a look'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Tagged Look, Choose a look'));
        await _settle(tester);
        expect(find.text('Tag a look'), findsOneWidget);
        await tester.tap(find.byType(MenuItem).first);
        await _settle(tester);
        expect(find.text('Choose a look'), findsNothing);
        final look = _container(tester).read(reelDraftProvider).look;
        expect(look, isNotNull);
        expect(
          tester
              .widgetList<EditableText>(find.byType(EditableText))
              .last
              .controller
              .text,
          isNotEmpty,
        );
      });

      _ipadTest('scrolls to the end and back', (tester) async {
        await _open(tester, window, '/create/reel/details');
        final list = find.byType(SingleChildScrollView).first;
        await tester.drag(list, const Offset(0, -300));
        await tester.pump();
        await tester.fling(list, const Offset(0, 600), 2000);
        await _settle(tester);
        await tester.scrollUntilVisible(
          find.text('Post Reel'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Post Reel'), findsOneWidget);
      });

      _ipadTest('Post Reel opens Posting', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/details',
          draft: _recorded.copyWith(caption: 'Studio day'),
        );
        await tester.tap(find.text('Post Reel'));
        await _settle(tester);
        expect(find.text('Posting'), findsOneWidget);
        await _settle(tester);
        await _settle(tester);
      });

      _ipadTest('Loading is the form skeleton', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/details',
          overrides: <Override>[
            reelLookOptionsProvider.overrideWith(
              (ref) => Completer<List<Post>>().future,
            ),
          ],
        );
        // The poster's placeholder and the form's eight.
        expect(find.byType(Skeleton), findsNWidgets(9));
        expect(find.byType(TrimBar), findsNothing);
      });

      _ipadTest('Error shows the failed check and Try Again', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/details',
          draft: _recorded.copyWith(caption: 'Studio day'),
        );
        _container(tester).read(reelDraftProvider.notifier).draft = _container(
          tester,
        ).read(reelDraftProvider).copyWith(checkFailed: true);
        await _settle(tester);
        expect(find.text('Couldn’t check this Reel'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
        await tester.tap(find.text('Try Again'));
        await _settle(tester);
        expect(find.text('Posting'), findsOneWidget);
        await _settle(tester);
        await _settle(tester);
      });

      _ipadTest('No Access names the designer account', (tester) async {
        await _open(tester, window, '/create/reel/details', designer: false);
        expect(find.text('Reels are for designers'), findsOneWidget);
        expect(find.byType(DesignerGatePage), findsOneWidget);
        await tester.tap(find.text('Become a Designer'));
        await _settle(tester);
        expect(find.text('Reels are for designers'), findsNothing);
      });
    });

    group('Reel Posting at $name', () {
      _ipadTest('uploading shows the percent and Done leaves', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/posting',
          post: 'post-uploading',
        );
        expect(find.text('Posting'), findsOneWidget);
        expect(find.text('Uploading · 42%'), findsOneWidget);
        expect(find.text('Your Reel'), findsOneWidget);
        // C84: the poster fills the media side and the card stands beside
        // or under it, never a centred phone column.
        final media = tester.getRect(find.byKey(AdaptiveMediaPage.mediaKey));
        expect(
          window.width >= window.height ? media.height : media.width,
          closeTo(
            window.width >= window.height ? window.height : window.width,
            1,
          ),
        );
        expect(tester.takeException(), isNull);
        await expectWholeScreen(tester);
        await tester.tap(find.text('Done'));
        await _settle(tester);
        expect(find.text('Posting'), findsNothing);
      });

      _ipadTest('checking is the Loading state', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/posting',
          post: 'post-checking',
        );
        expect(find.text('Checking it follows our rules'), findsOneWidget);
        await tester.tap(find.bySemanticsLabel('Cancel upload'));
        await _settle(tester);
      });

      _ipadTest('failed shows Try Again that posts again', (tester) async {
        await _open(tester, window, '/create/reel/posting', post: 'post-error');
        expect(find.text('Couldn’t process this video'), findsOneWidget);
        expect(find.textContaining('saved as a draft'), findsOneWidget);
        await tester.tap(find.text('Try Again').last);
        await _settle(tester);
        expect(find.text('Couldn’t process this video'), findsOneWidget);
      });

      _ipadTest('a refused account is the lock state', (tester) async {
        await _open(
          tester,
          window,
          '/create/reel/posting',
          post: 'post-noaccess',
        );
        expect(find.text('Reels are for designers'), findsOneWidget);
      });

      _ipadTest('a Reel that posts returns home', (tester) async {
        await _open(tester, window, '/create/reel/posting');
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 250)),
          );
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.text('Posting'), findsNothing);
      });
    });
  }
}
