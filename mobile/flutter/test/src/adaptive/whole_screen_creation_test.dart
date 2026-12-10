import 'dart:ui' show Size;

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show EdgeInsets, SizedBox;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'blank_area.dart';
import 'whole_screen.dart';

/// The C84 lock for capture, creation and the players: every page here
/// fills the iPad window in portrait and landscape, never leaving a blank
/// band wider than the page margin at either side (the phone screen lifted
/// into a column, a centred card or a lone 9:16 card on the ground).
class _Page {
  const _Page(
    this.name,
    this.path, {
    this.designer = false,
    this.camera,
    this.noHeight = false,
    this.reels,
    this.postStates = '',
    this.storyStates = '',
    this.before,
    this.patches = true,
    this.rowGutter = false,
  });

  final String postStates;
  final String storyStates;

  /// False for a page that still leaves an empty patch inside the window
  /// (an empty half-pane, space under a short form): it is held to the side
  /// bands only, and its redesign is open.
  final bool patches;

  /// A story person page: the three people of the sample tray make a row
  /// narrower than the 1133 wide window, so it is held to the patch rule
  /// there and to both rules elsewhere.
  final bool rowGutter;

  final String name;
  final String path;
  final bool designer;
  final CameraServiceFake Function()? camera;
  final bool noHeight;
  final ReelRepositoryFake Function()? reels;
  final Future<void> Function(WidgetTester tester)? before;
}

class _NoHeight extends MeasurementRepositoryFake {
  @override
  Future<double?> lastInputHeightCm() async => null;
}

class _Reels extends ReelRepositoryFake {
  _Reels({required this.empty}) : super(viewer: ViewerPersona.shopper.username);

  final bool empty;

  @override
  Future<List<Reel>> reels({bool following = false}) => empty
      ? Future<List<Reel>>.value(<Reel>[])
      : Future<List<Reel>>.error(StateError('offline'));
}

Future<void> _frames(WidgetTester tester, [int count = 6]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _shootBoth(WidgetTester tester) async {
  for (var i = 0; i < 2; i++) {
    await tester.tap(find.bySemanticsLabel('Take Photo'));
    await tester.pump();
    await tester.pump();
  }
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 700));
  }
}

Future<void> _storyPhoto(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Take photo').first);
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
  await _frames(tester);
  expect(find.bySemanticsLabel('Post story'), findsWidgets);
}

const ReelDraft _recorded = ReelDraft(
  poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
);

final List<_Page> _pages = <_Page>[
  const _Page('capture camera', '/capture', patches: false),
  _Page(
    'capture photo check',
    '/capture',
    camera: () => CameraServiceFake(frontSampleId: 'qc_no_body'),
    before: _shootBoth,
    patches: false,
  ),
  const _Page(
    'capture height',
    '/capture',
    noHeight: true,
    before: _shootBoth,
    patches: false,
  ),
  _Page(
    'capture permission',
    '/capture',
    camera: () => CameraServiceFake(permissionDenied: true),
    patches: false,
  ),
  const _Page('composer', '/create/post', designer: true),
  const _Page('story capture', '/create/story'),
  _Page(
    'story camera denied',
    '/create/story',
    camera: () => CameraServiceFake(permissionDenied: true),
    patches: false,
  ),
  const _Page('story edit', '/create/story', before: _storyPhoto),
  const _Page('reel record', '/create/reel', designer: true),
  const _Page('reel record gate', '/create/reel', patches: false),
  const _Page(
    'reel details',
    '/create/reel/details',
    designer: true,
    patches: false,
  ),
  const _Page('reel details gate', '/create/reel/details', patches: false),
  const _Page(
    'reel posting',
    '/create/reel/posting',
    designer: true,
    postStates: 'post-uploading',
    patches: false,
  ),
  const _Page('reels player and comments', '/reels'),
  _Page('reels empty', '/reels', reels: () => _Reels(empty: true)),
  _Page('reels error', '/reels', reels: () => _Reels(empty: false)),
  const _Page('your story', '/stories/own'),
  const _Page(
    'story, first person',
    '/stories/sartoria.marchetti',
    rowGutter: true,
  ),
  const _Page('story, middle person', '/stories/akosua.b', rowGutter: true),
  const _Page('story, last person', '/stories/obi.nnamdi', rowGutter: true),
  const _Page(
    'story loading',
    '/stories/obi.nnamdi',
    storyStates: 'loading',
    rowGutter: true,
  ),
  const _Page(
    'story error',
    '/stories/obi.nnamdi',
    storyStates: 'error',
    rowGutter: true,
  ),
  const _Page('capture guide', '/capture/guide', patches: false),
  const _Page('manual entry', '/capture/manual'),
];

Future<void> _open(
  WidgetTester tester,
  _Page page,
  Size size, {
  double textScale = 1,
}) async {
  useWindow(tester, size, textScale: textScale);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    settle: false,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    viewerPersona: page.designer
        ? ViewerPersona.designer
        : ViewerPersona.shopper,
    reelRepository:
        page.reels?.call() ??
        ReelRepositoryFake(
          viewer: page.designer
              ? ViewerPersona.designer.username
              : ViewerPersona.shopper.username,
          postStates: page.postStates,
        ),
    storyRepository: StoryRepositoryFake(states: page.storyStates),
    cameraService: page.camera?.call() ?? CameraServiceFake(),
    measurementRepository: page.noHeight ? _NoHeight() : null,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  await _frames(tester, 8);
  // Reel Details and Posting open on a recorded draft: without one they go
  // back to the camera.
  ProviderScope.containerOf(
    tester.element(find.byType(ApparuleApp)),
  ).read(reelDraftProvider.notifier).draft = switch (page.path) {
    '/create/reel/details' => _recorded,
    '/create/reel/posting' => _recorded.copyWith(caption: 'Studio day'),
    _ => const ReelDraft(),
  };
  routerOf(tester).go(page.path);
  await _frames(tester);
  await page.before?.call(tester);
  expect(
    routerOf(tester).routerDelegate.state.uri.path,
    page.path,
    reason: '${page.name} opened somewhere else',
  );
}

void _ipad(String description, Future<void> Function(WidgetTester) body) {
  testWidgets(description, (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    // The story and Reel timers never go idle: end on an empty tree.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

void main() {
  for (final size in sixIpadSizes) {
    group(size.name, () {
      for (final page in _pages) {
        _ipad('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          if (!(page.rowGutter && size.name == '1133x744')) {
            await expectWholeScreen(tester, reason: page.name);
          }
          if (page.patches) {
            await expectNoBlankArea(tester, reason: page.name);
          }
        });

        if (page.name == 'story edit' && size.size.width > size.size.height) {
          // Landscape (Figma 1024:40666): the edit controls sit inside the
          // 9:16 card, never at the far window edges.
          _ipad('story edit controls sit inside the card', (tester) async {
            await _open(tester, page, size.size);
            final card = CameraWindowLayout.of(size.size, EdgeInsets.zero).card;
            for (final label in <String>['Post story', 'Close']) {
              final found = find.bySemanticsLabel(label);
              expect(found, findsWidgets, reason: label);
              final at = tester.getCenter(found.first);
              expect(
                card.inflate(1).contains(at),
                isTrue,
                reason: '$label at $at, outside the card $card',
              );
            }
          });
        }

        _ipad('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
