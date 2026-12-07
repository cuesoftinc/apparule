import 'dart:ui' show Size;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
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
    this.portraitOnly = false,
    this.before,
  });

  final String postStates;

  /// The story carousel: the people beside the card fill a portrait
  /// window; in landscape the ground shows past the first and the last
  /// person, as the Figma iPad Stories frames and Instagram draw it.
  final bool portraitOnly;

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

final List<_Page> _pages = <_Page>[
  const _Page('capture camera', '/capture'),
  _Page(
    'capture photo check',
    '/capture',
    camera: () => CameraServiceFake(frontSampleId: 'qc_no_body'),
    before: _shootBoth,
  ),
  const _Page('capture height', '/capture', noHeight: true, before: _shootBoth),
  _Page(
    'capture permission',
    '/capture',
    camera: () => CameraServiceFake(permissionDenied: true),
  ),
  const _Page('composer', '/create/post', designer: true),
  const _Page('story capture', '/create/story'),
  _Page(
    'story camera denied',
    '/create/story',
    camera: () => CameraServiceFake(permissionDenied: true),
  ),
  const _Page('story edit', '/create/story', before: _storyPhoto),
  const _Page('reel record', '/create/reel', designer: true),
  const _Page('reel record gate', '/create/reel'),
  const _Page('reel details', '/create/reel/details', designer: true),
  const _Page('reel details gate', '/create/reel/details'),
  const _Page(
    'reel posting',
    '/create/reel/posting',
    designer: true,
    postStates: 'post-uploading',
  ),
  const _Page('reels player and comments', '/reels'),
  _Page('reels empty', '/reels', reels: () => _Reels(empty: true)),
  _Page('reels error', '/reels', reels: () => _Reels(empty: false)),
  const _Page('your story', '/stories/own', portraitOnly: true),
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
    storyRepository: StoryRepositoryFake(),
    cameraService: page.camera?.call() ?? CameraServiceFake(),
    measurementRepository: page.noHeight ? _NoHeight() : null,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  await _frames(tester, 8);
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
  for (final size in wholeScreenSizes) {
    group(size.name, () {
      for (final page in _pages) {
        if (page.portraitOnly && size.size.width > size.size.height) continue;
        _ipad('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          await expectWholeScreen(tester, reason: page.name);
        });

        _ipad('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }
    });
  }
}
