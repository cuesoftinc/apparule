import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/story_player.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/state_message_height.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// Story viewer extras and the story creator on the iPad frames: the Own
/// story with its neighbours, the Viewers card, the camera card, the Edit
/// card, the State Cards and the Posting column, with every tap, scroll,
/// drag, fling and swipe.
const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
];

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  String states = '',
  CameraServiceFake? camera,
}) async {
  useWindow(tester, size);
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  await pumpBootedApp(
    tester,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    storyRepository: StoryRepositoryFake(states: states),
    cameraService: camera,
    settle: false,
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  routerOf(tester).go(path);
  await _settle(tester);
}

/// Pumps a second in 200 ms frames: the story timers never go idle, so
/// `pumpAndSettle` would return early or time out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _shoot(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Take photo'));
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The 568 by 1010 story card of a window: the tall side less 123, nine
/// sixteenths wide.
Size _storyCard(Size window) {
  final h = window.height - 123;
  final w = h * 9 / 16;
  return Size(w, h);
}

/// The middle of the story card that is playing.
double _cardCentreX(WidgetTester tester) =>
    tester.getRect(find.byType(StoryCardFrame).first).center.dx;

/// A widget test on iOS, the platform override cleared before the binding
/// checks its invariants.
void _ipadTest(String name, Future<void> Function(WidgetTester) body) {
  testWidgets(name, (tester) async {
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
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
  for (final window in _windows) {
    final name = '${window.width.toInt()}x${window.height.toInt()}';
    final centre = Offset(window.width / 2, window.height / 2);
    final story = _storyCard(window);

    group('Story Own at $name', () {
      _ipadTest('card, no rail, Seen by and the neighbour', (tester) async {
        await _open(tester, window, '/stories/own');
        expect(find.byType(AppSideRail), findsNothing);
        expect(find.text('Seen by 3'), findsOneWidget);
        final card = tester.getRect(find.byType(StoryCardFrame).first);
        expect(card.width, closeTo(story.width, 1));
        // Your story leads the row, so the row stops at the left margin and
        // the people after it fill the width.
        expect(card.left, closeTo(AdaptiveMetrics.pageMargin(window.width), 1));
        expect(card.top, closeTo(window.height > window.width ? 30 : 24, 1));
        expect(find.byType(PageView), findsOneWidget);
      });

      _ipadTest('tap Seen by opens the Viewers card, a drag down closes it', (
        tester,
      ) async {
        await _open(tester, window, '/stories/own');
        await tester.tap(find.text('Seen by 3'));
        await _settle(tester);
        expect(find.text('Viewers'), findsOneWidget);
        expect(find.text('Delete This Story'), findsOneWidget);
        final card = tester.getRect(
          find
              .ancestor(
                of: find.text('Viewers'),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        final shortest = window.shortestSide;
        final wide = 540 + ((shortest - 744).clamp(0, 90)) * 40 / 90;
        expect(card.width, closeTo(wide, 1));
        expect(card.center.dx, closeTo(centre.dx, 1));
        expect(card.center.dy, closeTo(centre.dy, 2));
        // The card is inside the modal host, over the rail slot.
        expect(find.byType(ModalHost), findsOneWidget);

        await tester.drag(find.text('Viewers'), const Offset(0, 300));
        await _settle(tester);
        expect(find.text('Viewers'), findsNothing);
      });

      _ipadTest('a tap on the scrim closes the Viewers card', (tester) async {
        await _open(tester, window, '/stories/own');
        await tester.tap(find.text('Seen by 3'));
        await _settle(tester);
        await tester.tapAt(const Offset(4, 4));
        await _settle(tester);
        expect(find.text('Viewers'), findsNothing);
      });

      _ipadTest('a swipe up opens the Viewers card', (tester) async {
        await _open(tester, window, '/stories/own');
        await tester.flingFrom(
          Offset(_cardCentreX(tester), window.height * 0.45),
          const Offset(0, -300),
          2000,
        );
        await _settle(tester);
        expect(find.text('Viewers'), findsOneWidget);
      });

      _ipadTest('a swipe sideways moves to the next person', (tester) async {
        await _open(tester, window, '/stories/own');
        final before = find.byType(StoryPlayer);
        expect(before, findsOneWidget);
        await tester.flingFrom(
          Offset(_cardCentreX(tester), window.height * 0.45),
          const Offset(-300, 0),
          1500,
        );
        await _settle(tester);
        expect(find.text('Seen by 3'), findsNothing);
      });

      _ipadTest('Viewers card scrolls its list and opens a viewer', (
        tester,
      ) async {
        await _open(tester, window, '/stories/own');
        await tester.tap(find.text('Seen by 3'));
        await _settle(tester);
        final list = find.descendant(
          of: find.ancestor(
            of: find.text('Viewers'),
            matching: find.byType(ClipRRect),
          ),
          matching: find.byType(SingleChildScrollView),
        );
        expect(list, findsOneWidget);
        await tester.drag(list, const Offset(0, -200));
        await _settle(tester);
        await tester.drag(list, const Offset(0, 200));
        await _settle(tester);
        await tester.tap(find.text('Delete This Story'));
        await _settle(tester);
        expect(find.text('Delete this story?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await _settle(tester);
        expect(find.text('Viewers'), findsOneWidget);
      });

      _ipadTest('Own Error sits on a State Card centred on the story card', (
        tester,
      ) async {
        await _open(tester, window, '/stories/own', states: 'own-error');
        expect(find.text('Couldn’t load your story'), findsOneWidget);
        final card = tester.getRect(find.byType(StoryStateCard));
        final slate = tester.getRect(find.byType(StoryCardFrame).first);
        expect(card.width, closeTo(math.min(409, story.width - 32), 0.5));
        expect(card.center.dx, closeTo(slate.center.dx, 1));
        expect(card.center.dy, closeTo(slate.top + story.height / 2, 1));
        await tester.tap(find.text('Try Again'));
        await _settle(tester);
      });

      _ipadTest('Own Loading fills the card with skeleton', (tester) async {
        await _open(tester, window, '/stories/own', states: 'own-loading');
        expect(find.byType(Skeleton), findsWidgets);
        final media = tester.getRect(find.byType(Skeleton).first);
        expect(media.width, closeTo(story.width, 1));
        expect(media.height, closeTo(story.height, 1));
      });
    });

    group('Story Viewers states at $name', () {
      for (final (states, title) in <(String, String)>[
        ('viewers-empty', 'No viewers yet'),
        ('viewers-error', 'Couldn’t load viewers'),
      ]) {
        _ipadTest('$states card is centred and content sized', (tester) async {
          await _open(tester, window, '/stories/own', states: states);
          await tester.tap(find.bySemanticsLabel(RegExp('Seen by')).first);
          await _settle(tester);
          expect(find.text(title), findsOneWidget);
          final card = tester.getRect(
            find
                .ancestor(
                  of: find.text('Viewers'),
                  matching: find.byType(ClipRRect),
                )
                .first,
          );
          expect(card.center.dx, closeTo(centre.dx, 1));
          expect(card.center.dy, closeTo(centre.dy, 2));
          // The card hugs its title band (8 above and below a Heading
          // line), 4 above the message and 4 under it.
          final heading =
              AppTypeTokens.heading.fontSize! * AppTypeTokens.heading.height!;
          final state = states == 'viewers-empty'
              ? stateMessageHeight(bodyLines: 2, action: false)
              : stateMessageHeight(bodyLines: 1);
          expect(
            card.height,
            closeTo(
              2 * AppSpaceTokens.s8 + heading + 2 * AppSpaceTokens.s4 + state,
              1,
            ),
          );
          if (states == 'viewers-error') {
            await tester.tap(find.text('Try Again'));
            await _settle(tester);
          }
        });
      }

      _ipadTest('viewers-loading card shows five skeleton rows', (
        tester,
      ) async {
        await _open(tester, window, '/stories/own', states: 'viewers-loading');
        await tester.tap(find.bySemanticsLabel(RegExp('Seen by')).first);
        await _settle(tester);
        final card = tester.getRect(
          find
              .ancestor(
                of: find.text('Viewers'),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(card.height, closeTo(315, 4));
        expect(card.center.dy, closeTo(centre.dy, 2));
      });
    });

    group('Story Creator at $name', () {
      _ipadTest('Capture is the 9:16 card as tall as the window allows', (
        tester,
      ) async {
        await _open(tester, window, '/create/story');
        expect(find.byType(AppSideRail), findsNothing);
        expect(find.byType(CameraChrome), findsOneWidget);
        final layout = CameraWindowLayout.of(window, EdgeInsets.zero);
        final card = tester.getRect(find.byKey(CameraWindowLayout.cardKey));
        expect(card, rectMoreOrLessEquals(layout.card, epsilon: 1));
        expect(card.width / card.height, closeTo(9 / 16, 0.01));
        expect(card.center.dx, closeTo(centre.dx, 1));
        // Landscape draws the chrome inside the card (Figma 1024:40666);
        // portrait keeps the close and the tools at the left margin.
        final close = tester.getRect(find.bySemanticsLabel('Close'));
        if (layout.landscape) {
          expect(card.inflate(1).contains(close.center), isTrue);
        } else {
          expect(close.right, lessThan(card.left));
          expect(close.left, lessThanOrEqualTo(layout.margin));
        }
      });

      _ipadTest('Capture taps: mode, gallery, close', (tester) async {
        await _open(tester, window, '/create/story');
        expect(find.text('Story'), findsWidgets);
        await tester.tap(find.bySemanticsLabel('Close'));
        await _settle(tester);
        expect(find.byType(CameraChrome), findsNothing);
      });

      _ipadTest('Capture denied is a State Card in the camera card', (
        tester,
      ) async {
        await _open(
          tester,
          window,
          '/create/story',
          camera: CameraServiceFake(permissionDenied: true),
        );
        expect(find.byType(StateMessage), findsOneWidget);
        final layout = CameraWindowLayout.of(window, EdgeInsets.zero);
        final card = tester.getRect(find.byType(StoryStateCard));
        expect(card.width, closeTo(math.min(409, layout.card.width - 32), 0.5));
        expect(card.center.dx, closeTo(layout.card.center.dx, 1));
        expect(card.center.dy, closeTo(layout.card.center.dy, 1));
        // The gallery still works without the camera.
        expect(find.bySemanticsLabel('Gallery'), findsOneWidget);
        await tester.tap(find.text('Open Settings'));
        await tester.pump();
        await tester.tap(find.bySemanticsLabel('Close'));
        await _settle(tester);
        expect(find.byType(StoryStateCard), findsNothing);
      });

      _ipadTest('Edit is the story card with the controls around it', (
        tester,
      ) async {
        await _open(tester, window, '/create/story', states: 'post-uploading');
        await _shoot(tester);
        expect(find.text('Followers'), findsOneWidget);
        final layout = CameraWindowLayout.of(window, EdgeInsets.zero);
        final audience = tester.getRect(find.text('Followers'));
        final post = tester.getRect(find.bySemanticsLabel('Post story'));
        // The audience and Post stand under the card in portrait and along
        // its foot in landscape, the tools at its top left (Figma 1024:40666).
        final text = tester.getRect(find.bySemanticsLabel('Text'));
        if (layout.landscape) {
          final inside = layout.card.inflate(1);
          expect(inside.contains(audience.center), isTrue);
          expect(inside.contains(post.center), isTrue);
          expect(inside.contains(text.center), isTrue);
          expect(post.center.dy, greaterThan(layout.card.center.dy));
        } else {
          expect(audience.top, greaterThan(layout.card.bottom));
          expect(post.top, greaterThan(layout.card.bottom));
          expect(text.right, lessThan(layout.card.left));
        }
        await tester.tap(find.bySemanticsLabel('Text'));
        await tester.pump();
        await tester.enterText(find.byType(TextField), 'Ready in five days');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await _settle(tester);
        expect(find.text('Ready in five days'), findsOneWidget);
      });

      _ipadTest('Posting fills the window: the photo beside the card (C84)', (
        tester,
      ) async {
        await _open(tester, window, '/create/story', states: 'post-uploading');
        await _shoot(tester);
        await tester.tap(find.bySemanticsLabel('Post story'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Posting'), findsOneWidget);
        expect(find.text('Uploading · 42%'), findsOneWidget);
        final media = tester.getRect(find.byKey(AdaptiveMediaPage.mediaKey));
        final copy = tester.getRect(find.byKey(AdaptiveMediaPage.copyKey));
        final done = tester.getRect(find.widgetWithText(Button, 'Done'));
        if (window.width >= window.height) {
          // The photo fills the left edge to edge; the card stands beside.
          expect(media.left, 0);
          expect(media.height, closeTo(window.height, 1));
          expect(copy.left, greaterThanOrEqualTo(media.right));
        } else {
          // The photo runs the full width; the card and Done sit under it.
          expect(media.width, closeTo(window.width, 1));
          expect(copy.top, greaterThanOrEqualTo(media.bottom));
          expect(done.top, greaterThanOrEqualTo(media.bottom));
        }
        expect(tester.takeException(), isNull);
        await expectWholeScreen(tester);
        await tester.tap(find.text('Done'));
        await _settle(tester);
      });

      _ipadTest('Posting No Access is the empty state under the header', (
        tester,
      ) async {
        await _open(tester, window, '/create/story', states: 'post-noaccess');
        await _shoot(tester);
        await tester.tap(find.bySemanticsLabel('Post story'));
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Stories are not available'), findsOneWidget);
        await tester.tap(find.text('Back to Home'));
        await _settle(tester);
      });
    });
  }
}
