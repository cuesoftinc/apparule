import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/own_story_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Where the story states draw against the Figma `Empty State` instance on
/// the same frame (393 x 852 iOS, 412 x 915 Android): the instance top
/// includes its own 32 dp padding.
Future<void> _pump(
  WidgetTester tester,
  Widget screen, {
  required bool ios,
  required String states,
  CameraServiceFake? camera,
  double? bottom,
}) async {
  final inset = bottom ?? (ios ? 34.0 : 16.0);
  if (ios) debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  tester.view
    ..physicalSize = ios ? const Size(393, 852) : const Size(412, 915)
    ..devicePixelRatio = 1
    ..padding = FakeViewPadding(top: ios ? 54 : 24, bottom: inset)
    ..viewPadding = FakeViewPadding(top: ios ? 54 : 24, bottom: inset);
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    reducedMotion: true,
    screen,
    storyRepository: StoryRepositoryFake(states: states),
    cameraService: camera,
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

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
  for (final ios in <bool>[true, false]) {
    final tag = ios ? 'iOS' : 'Android';

    testWidgets('$tag Story Viewer No Access sits on the Figma instance', (
      tester,
    ) async {
      try {
        await _pump(
          tester,
          const StoryViewerScreen(username: 'sartoria.marchetti'),
          ios: ios,
          states: 'noaccess',
        );
        final rect = tester.getRect(find.byType(StateMessage));
        expect(rect.top, closeTo(ios ? 276 : 308, 2), reason: 'top');
        expect(rect.height, closeTo(251, 0.5), reason: 'height');
        expect(rect.center.dx, closeTo(ios ? 196.5 : 206, 0.5));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('$tag Story Creator camera access sits on the Figma instance', (
      tester,
    ) async {
      try {
        await _pump(
          tester,
          const StoryCreatorScreen(),
          ios: ios,
          states: '',
          camera: CameraServiceFake(permissionDenied: true),
        );
        final rect = tester.getRect(find.byType(StateMessage));
        expect(rect.top, closeTo(ios ? 276 : 308, 2), reason: 'top');
        expect(rect.height, closeTo(272, 0.5), reason: 'height');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets(
      '$tag Story Creator Posting No Access sits on the Figma instance',
      (
        tester,
      ) async {
        try {
          await _pump(
            tester,
            const StoryCreatorScreen(),
            ios: ios,
            states: 'post-noaccess',
          );
          await tester.tap(find.bySemanticsLabel('Take photo'));
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 250)),
            );
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.tap(find.bySemanticsLabel('Post story'));
          for (var i = 0; i < 4; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 250)),
            );
            await tester.pump(const Duration(milliseconds: 400));
          }
          final rect = tester.getRect(find.byType(StateMessage));
          expect(rect.top, closeTo(ios ? 260 : 296, 2), reason: 'top');
          expect(rect.height, closeTo(272, 0.5), reason: 'height');
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );

    testWidgets('$tag Story Viewers Empty sits on the Figma instance', (
      tester,
    ) async {
      try {
        await _pump(
          tester,
          const OwnStoryScreen(),
          ios: ios,
          states: 'viewers-empty',
          bottom: 24,
        );
        await tester.tap(find.bySemanticsLabel(RegExp('Seen by')).first);
        await tester.pumpAndSettle();
        final rect = tester.getRect(find.byType(StateMessage));
        expect(rect.top, closeTo(ios ? 486 : 549, 2), reason: 'top');
        expect(rect.height, closeTo(216, 0.5), reason: 'height');
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
