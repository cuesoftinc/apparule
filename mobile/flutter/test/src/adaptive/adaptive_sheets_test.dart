import 'dart:async';

import 'package:apparule/src/core/ui/adaptive/menu_card.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Sheets and menus on the iPad frames: the Create Menu, the Repost card and
/// its toasts, the Look Sheet and the Reels comments card, with every tap,
/// scroll, drag, fling and swipe.
const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
];

/// A post repository that fails every look-up and repost.
class _FailingPosts extends PostRepositoryFake {
  @override
  Future<Post> post(String id) => Future<Post>.error(StateError('offline'));

  @override
  Future<Post> toggleRepost(String id) =>
      Future<Post>.error(StateError('offline'));
}

/// A post repository that fails only the repost.
class _RepostFails extends PostRepositoryFake {
  @override
  Future<Post> toggleRepost(String id) =>
      Future<Post>.error(StateError('offline'));
}

/// A post repository whose looks have a 3D garment ready, so Try On shows.
class _TryableLooks extends PostRepositoryFake {
  @override
  Future<Post> post(String id) async =>
      (await super.post(id)).copyWith(tryOnReady: true);
}

/// A post repository whose comments answer with [_comments].
class _CommentsState extends PostRepositoryFake {
  _CommentsState(this._comments);

  final Future<List<PostComment>> Function() _comments;

  @override
  Future<List<PostComment>> comments(String postId) => _comments();
}

/// A post detail that answers when the test says.
class _HangingDetail extends PostDetailViewModel {
  _HangingDetail(this._post);

  final Future<Post> _post;

  @override
  Future<Post> build(String postId) => _post;
}

Future<void> _open(
  WidgetTester tester,
  Size size,
  String path, {
  PostRepository? posts,
  bool designer = false,
  List<Override> overrides = const <Override>[],
}) async {
  useWindow(tester, size);
  _ignoreForeignOverflows(tester);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    postRepository: posts,
    overrides: overrides,
    earningsRepository: designer
        ? EarningsRepositoryFake(viewer: 'maisonadaora')
        : null,
  );
  routerOf(tester).go(path);
  // The Reels track repeats, so it never settles.
  if (path == '/reels') {
    await _frames(tester);
  } else {
    await tester.pumpAndSettle();
  }
}

final Finder _railCreate = find.descendant(
  of: find.byType(AppSideRail),
  matching: find.bySemanticsLabel('Create'),
);

final Finder _commentList = find.descendant(
  of: find.byType(ReelCommentsSheet),
  matching: find.byType(ListView),
);

/// Scrolls the first post's repost button into view and taps it.
Future<void> _tapRepost(WidgetTester tester, String label) async {
  final button = find.bySemanticsLabel(label).first;
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// Drops the layout overflows the Reels and Request screens under a sheet
/// raise in the test font; an overflow in a sheet of this area still fails.
void _ignoreForeignOverflows(WidgetTester tester) {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.toString();
    final ours = <String>[
      'look_sheet.dart',
      'menu_card.dart',
      'reel_comments_sheet.dart',
      'social_sheets.dart',
      'core/ui/sheet.dart',
      'top_toast.dart',
    ].any(text.contains);
    if (text.contains('overflowed') && !ours) return;
    previous?.call(details);
  };
  addTearDown(() => FlutterError.onError = previous);
}

/// Pumps frames across a toast's life (the Reels track never settles).
Future<void> _frames(WidgetTester tester, {int seconds = 1}) async {
  for (var i = 0; i < seconds * 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  for (final window in _windows) {
    final name = '${window.width.toInt()}x${window.height.toInt()}';
    final centre = Offset(window.width / 2, window.height / 2);

    group('Create Menu at $name', () {
      testWidgets('a buyer sees Story alone on a 320 card, centred', (
        tester,
      ) async {
        await _open(tester, window, '/');
        await tester.tap(_railCreate);
        await tester.pumpAndSettle();
        expect(find.text('Story'), findsOneWidget);
        expect(find.text('Look'), findsNothing);
        expect(find.text('Shared for 24 hours'), findsNothing);
        final card = tester.getRect(
          find.descendant(
            of: find.byType(MenuCard),
            matching: find.byType(ClipRRect),
          ),
        );
        expect(card.width, 320);
        expect(card.center.dx, closeTo(centre.dx, 2));
        expect(card.center.dy, closeTo(centre.dy, 2));
        expect(find.byType(AppSideRail), findsOneWidget);
      });

      testWidgets(
        'a designer sees Story, Look and Reel; a tap outside closes',
        (tester) async {
          await _open(tester, window, '/', designer: true);
          await tester.tap(_railCreate);
          await tester.pumpAndSettle();
          expect(find.text('Story'), findsOneWidget);
          expect(find.text('Look'), findsOneWidget);
          expect(find.text('Reel'), findsOneWidget);
          await tester.tapAt(const Offset(8, 8));
          await tester.pumpAndSettle();
          expect(find.text('Look'), findsNothing);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('Story opens the story creator and closes the menu', (
        tester,
      ) async {
        await _open(tester, window, '/');
        await tester.tap(_railCreate);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Story'));
        await _frames(tester);
        expect(find.byType(MenuCard), findsNothing);
        expect(tester.takeException(), isNull);
      });
    });

    group('Repost at $name', () {
      testWidgets('a card of 360 asks, reposts and toasts at the top', (
        tester,
      ) async {
        await _open(tester, window, '/');
        await _tapRepost(tester, 'Repost');
        expect(find.text('Repost to Your Profile'), findsOneWidget);
        final head = tester.getCenter(find.text('Repost').last);
        expect(head.dx, closeTo(centre.dx, 2));
        await tester.tap(find.text('Repost to Your Profile'));
        await tester.pump(const Duration(milliseconds: 600));
        final toast = find.text('Reposted to your profile');
        expect(toast, findsOneWidget);
        // Home fills the page beside the rail (C84): the toast stands at the
        // top centre of that page.
        final page =
            (tester.getRect(find.byType(AppSideRail)).right + window.width) / 2;
        expect(tester.getCenter(toast).dx, closeTo(page, 40));
        expect(tester.getCenter(toast).dy, lessThan(120));
        await tester.pump(const Duration(seconds: 4));
        expect(toast, findsNothing);
      });

      testWidgets('a reposted post offers Remove Repost and toasts it', (
        tester,
      ) async {
        await _open(tester, window, '/');
        await _tapRepost(tester, 'Repost');
        await tester.tap(find.text('Repost to Your Profile'));
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await _tapRepost(tester, 'Remove repost');
        expect(find.text('Remove Repost'), findsOneWidget);
        await tester.tap(find.text('Remove Repost'));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Repost removed'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      });

      testWidgets('a drag down on the head and a tap outside close it', (
        tester,
      ) async {
        await _open(tester, window, '/');
        await _tapRepost(tester, 'Repost');
        await tester.fling(
          find.text('Repost').last,
          const Offset(0, 300),
          1500,
        );
        await tester.pumpAndSettle();
        expect(find.text('Repost to Your Profile'), findsNothing);
        await _tapRepost(tester, 'Repost');
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.text('Repost to Your Profile'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('a failed repost toasts the error', (tester) async {
        await _open(tester, window, '/', posts: _RepostFails());
        await _tapRepost(tester, 'Repost');
        await tester.tap(find.text('Repost to Your Profile'));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('Couldn’t repost. Try again.'), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
      });
    });

    group('Look Sheet at $name', () {
      testWidgets('shows the look, scrolls and routes both buttons', (
        tester,
      ) async {
        await _open(tester, window, '/reels', posts: _TryableLooks());
        await _frames(tester);
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);
        expect(find.text('Request This Look'), findsOneWidget);
        expect(find.text('Try On'), findsOneWidget);
        expect(find.text('Made to Measure'), findsWidgets);
        final card = tester.getRect(
          find
              .descendant(
                of: find.byType(Sheet),
                matching: find.byType(ClipRRect),
              )
              .first,
        );
        expect(card.center.dx, closeTo(centre.dx, 2));
        expect(card.width, window.shortestSide >= 834 ? 580 : 540);
        await tester.drag(find.text('Request This Look'), const Offset(0, -60));
        await _frames(tester);
        await tester.tap(find.text('Follow').last);
        await _frames(tester);
        expect(find.text('Following'), findsWidgets);
        await tester.tap(find.text('Request This Look'));
        await _frames(tester, seconds: 2);
        expect(find.text('Request This Look'), findsNothing);
        expect(find.byType(RequestStepperScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Try On opens the try-on screen', (tester) async {
        await _open(tester, window, '/reels', posts: _TryableLooks());
        await _frames(tester);
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);
        await tester.tap(find.text('Try On'));
        await _frames(tester, seconds: 2);
        expect(find.text('Request This Look'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('an unreachable look shows the error and Try Again', (
        tester,
      ) async {
        await _open(tester, window, '/reels', posts: _FailingPosts());
        await _frames(tester);
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);
        expect(find.byType(StateMessage), findsWidgets);
        expect(find.text('Couldn’t load this look'), findsOneWidget);
        await tester.tap(find.text('Try Again').last);
        await _frames(tester);
        await tester.tapAt(const Offset(8, 8));
        await _frames(tester);
        expect(find.text('Couldn’t load this look'), findsNothing);
      });
    });

    group('Reels comments at $name', () {
      testWidgets('open as a card or a panel, scroll and compose', (
        tester,
      ) async {
        await _open(tester, window, '/reels');
        await _frames(tester);
        final panel = window.width >= 840;
        if (!panel) {
          await tester.tap(find.bySemanticsLabel('Comment').first);
          await _frames(tester);
        }
        expect(find.text('Comments'), findsOneWidget);
        final title = tester.getCenter(find.text('Comments'));
        if (!panel) expect(title.dx, closeTo(centre.dx, 2));
        await tester.tap(find.text('🔥'));
        await _frames(tester);
        await tester.enterText(
          find.descendant(
            of: find.byType(ReelCommentsSheet),
            matching: find.byType(TextField),
          ),
          'Gorgeous',
        );
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await _frames(tester);
        await tester.drag(_commentList, const Offset(0, -120));
        await _frames(tester);
        await tester.fling(_commentList, const Offset(0, 200), 1200);
        await _frames(tester);
        // The list is long: drag on until the new comment shows.
        await tester.dragUntilVisible(
          find.text('Gorgeous', findRichText: true),
          _commentList,
          const Offset(0, -4000),
          maxIteration: 60,
        );
        await _frames(tester);
        expect(find.text('Gorgeous', findRichText: true), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (!panel) {
          await tester.fling(find.text('Comments'), const Offset(0, 400), 1500);
          await _frames(tester, seconds: 2);
          expect(find.text('Comments'), findsNothing);
        }
      });
    });

    group('Reels comments states at $name', () {
      for (final state in <String>['loading', 'empty', 'error']) {
        testWidgets('$state keeps the composer and a centred message', (
          tester,
        ) async {
          final completer = Completer<List<PostComment>>();
          addTearDown(() {
            if (!completer.isCompleted) completer.complete(<PostComment>[]);
          });
          await _open(
            tester,
            window,
            '/reels',
            posts: _CommentsState(
              () => switch (state) {
                'loading' => completer.future,
                'empty' => Future<List<PostComment>>.value(<PostComment>[]),
                _ => Future<List<PostComment>>.error(StateError('offline')),
              },
            ),
          );
          final panel = window.width >= 840;
          if (!panel) {
            await tester.tap(find.bySemanticsLabel('Comment').first);
            await _frames(tester);
          }
          expect(find.text('Comments'), findsOneWidget);
          expect(find.text('Add a comment…'), findsOneWidget);
          switch (state) {
            case 'empty':
              expect(find.text('No comments yet'), findsOneWidget);
            case 'error':
              expect(find.text('Couldn’t load comments'), findsOneWidget);
              await tester.tap(find.text('Try Again'));
              await _frames(tester);
            default:
              expect(find.byType(Skeleton), findsWidgets);
          }
          expect(tester.takeException(), isNull);
        });
      }
    });

    group('Look Sheet loading at $name', () {
      testWidgets('shows skeleton blocks under the title', (tester) async {
        final completer = Completer<Post>();
        addTearDown(() {
          if (!completer.isCompleted) completer.completeError(StateError('x'));
        });
        await _open(
          tester,
          window,
          '/reels',
          overrides: <Override>[
            postDetailViewModelProvider.overrideWith2(
              (_) => _HangingDetail(completer.future),
            ),
          ],
        );
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);
        expect(find.byType(Skeleton), findsWidgets);
        expect(find.text('Request This Look'), findsNothing);
        await tester.tapAt(const Offset(8, 8));
        await _frames(tester);
        expect(find.byType(Skeleton), findsNothing);
      });
    });
  }
}
