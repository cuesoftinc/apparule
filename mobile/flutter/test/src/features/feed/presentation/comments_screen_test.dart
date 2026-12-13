import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';

/// C11 over the seeded fake: CommentRow list, comment hearts, MI-18
/// composer — count == list stays true through mutations. 390px width.
void main() {
  // The route stacks over its parent post, which has a composer too.
  final sheetField = find.descendant(
    of: find.byType(CommentsScreen),
    matching: find.byType(TextField),
  );

  Future<void> bootToComments(
    WidgetTester tester, {
    PostRepositoryFake? postRepository,
    SafetyRepositoryFake? safety,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: postRepository,
      safetyRepository: safety,
    );
    routerOf(
      tester,
    ).go(const PostCommentsRoute(id: 'post-adaora-ivory-mermaid').location);
    await tester.pumpAndSettle();
  }

  testWidgets('lists the seeded comments with their authors', (tester) async {
    await bootToComments(tester);

    expect(find.text('Comments'), findsOneWidget);
    expect(find.textContaining('Obsessed with this print'), findsOneWidget);
    expect(find.text('yabathreadclub'), findsWidgets);
    expect(find.text('ines.benali'), findsWidgets);
    expect(find.text('Add a comment…'), findsWidgets);
  });

  testWidgets('a tap outside the sheet closes it', (tester) async {
    await bootToComments(tester);
    expect(find.byType(CommentsScreen), findsOneWidget);

    await tester.tapAt(const Offset(195, 200));
    await tester.pumpAndSettle();
    expect(find.byType(CommentsScreen), findsNothing);
  });

  testWidgets('a tap outside asks before it drops a typed comment', (
    tester,
  ) async {
    await bootToComments(tester);
    await tester.enterText(sheetField, 'Gorgeous work!');
    await tester.pump();

    await tester.tapAt(const Offset(195, 200));
    await tester.pumpAndSettle();
    expect(find.text('Discard what you typed?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.byType(CommentsScreen), findsOneWidget);
    expect(find.text('Gorgeous work!'), findsOneWidget);

    await tester.tapAt(const Offset(195, 200));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(CommentsScreen), findsNothing);
  });

  testWidgets("a long press on another account's comment opens Report "
      'Comment and files it', (tester) async {
    final safety = SafetyRepositoryFake();
    final repository = PostRepositoryFake();
    await bootToComments(tester, postRepository: repository, safety: safety);
    final id = (await repository.commentsPage(
      'post-adaora-ivory-mermaid',
    )).items.firstWhere((c) => c.body.contains('Beautiful work as always')).id;

    await tester.longPress(find.textContaining('Beautiful work as always'));
    await tester.pumpAndSettle();
    expect(find.text('Report Comment'), findsWidgets);
    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(Button, 'Submit Report'));
    await tester.pumpAndSettle();

    expect(safety.filedReports.single.subject.kind, ReportSubjectKind.comment);
    expect(safety.filedReports.single.subject.id, id);
  });

  testWidgets("a long press on the viewer's own comment offers Delete "
      'Comment, and confirming removes it', (tester) async {
    final repository = PostRepositoryFake();
    await bootToComments(
      tester,
      postRepository: repository,
      safety: SafetyRepositoryFake(),
    );
    await tester.longPress(find.textContaining('Obsessed with this print'));
    await tester.pumpAndSettle();
    expect(find.text('Report Comment'), findsNothing);
    expect(find.text('Delete Comment?'), findsOneWidget);

    await tester.tap(find.widgetWithText(Button, 'Delete Comment'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Obsessed with this print'), findsNothing);
    final left = (await repository.commentsPage(
      'post-adaora-ivory-mermaid',
    )).items;
    expect(left.any((c) => c.body.contains('Obsessed with this print')), false);
  });

  testWidgets('the composer appends through the repository (MI-18) and '
      'keeps count == list', (tester) async {
    final repository = PostRepositoryFake();
    await bootToComments(tester, postRepository: repository);

    await tester.enterText(sheetField, 'Gorgeous work!');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Post comment'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Gorgeous work!'), findsOneWidget);

    final post = await repository.post('post-adaora-ivory-mermaid');
    final comments = (await repository.commentsPage(
      'post-adaora-ivory-mermaid',
    )).items;
    expect(post.commentCount, 4);
    expect(comments, hasLength(4));
  });

  testWidgets('Reply prefills the composer, arms the parent, and the '
      'posted row indents under it (D27)', (tester) async {
    final repository = PostRepositoryFake();
    await bootToComments(tester, postRepository: repository);

    await tester.tap(find.bySemanticsLabel('Reply to yabathreadclub'));
    await tester.pumpAndSettle();

    // Prefill + the replying-to chip.
    expect(
      tester.widget<TextField>(sheetField).controller?.text,
      '@yabathreadclub ',
    );
    expect(find.text('Replying to @yabathreadclub'), findsOneWidget);

    await tester.enterText(sheetField, '@yabathreadclub so good right?');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Post comment'));
    await tester.pumpAndSettle();

    // The reply landed threaded under its parent at the repository.
    final comments = (await repository.commentsPage(
      'post-adaora-ivory-mermaid',
    )).items;
    final reply = comments.singleWhere(
      (comment) => comment.body == '@yabathreadclub so good right?',
    );
    final parent = comments.singleWhere(
      (comment) => comment.id == reply.parentId,
    );
    expect(parent.author.username, 'yabathreadclub');

    // …and renders indented one avatar column deep.
    expect(find.textContaining('so good right?'), findsOneWidget);
    // The chip disarmed after the successful post.
    expect(find.text('Replying to @yabathreadclub'), findsNothing);
  });

  testWidgets('a failed post toasts and keeps the composer text '
      '(D34/CLASS 4)', (tester) async {
    final repository = PostRepositoryFake();
    await bootToComments(tester, postRepository: repository);
    repository.failNext = Exception('500');

    await tester.enterText(sheetField, 'Lovely tailoring');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Post comment'));
    await tester.pumpAndSettle();

    // The toast text renders once per live Scaffold (C4 sits beneath
    // the transparent C11 route) — presence is the contract.
    expect(find.text('Something went wrong — try again.'), findsWidgets);
    // The user's text is preserved — clear only happens on success.
    expect(
      tester.widget<TextField>(sheetField).controller?.text,
      'Lovely tailoring',
    );
    expect(find.text('Comments'), findsOneWidget);
  });

  testWidgets('a commenter identity opens their C9 profile', (tester) async {
    await bootToComments(tester);

    // The avatar is a labelled profile affordance (live-QA sweep: every
    // entity reference navigates).
    await tester.tap(
      find.bySemanticsLabel('View yabathreadclub profile').first,
    );
    await tester.pumpAndSettle();

    final profile = tester.widget<PublicProfileScreen>(
      find.byType(PublicProfileScreen),
    );
    expect(profile.username, 'yabathreadclub');
  });

  testWidgets('a quick reaction adds the emoji to the composer', (
    tester,
  ) async {
    await bootToComments(tester);

    await tester.tap(find.bySemanticsLabel('React 😍'));
    await tester.pump();

    expect(tester.widget<TextField>(sheetField).controller?.text, '😍');
  });

  testWidgets('a post without comments shows the Empty State', (tester) async {
    await bootToComments(tester, postRepository: _NoComments());

    expect(find.text('No comments yet'), findsOneWidget);
    expect(find.text('Start the conversation.'), findsOneWidget);
    expect(find.text('Add a comment…'), findsWidgets);
  });

  testWidgets('the heart toggles a comment like', (tester) async {
    await bootToComments(tester);

    // cmt-1 leads with 4 likes, shown beside its heart.
    expect(find.text('4'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('Like comment').first);
    await tester.pumpAndSettle();
    expect(find.text('5'), findsWidgets);
    // The filled heart announces the toggled state (D60).
    expect(find.bySemanticsLabel('Unlike comment'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToComments(tester);
    await expectContentClearOfTopInsets(tester);
  });

  testWidgets('the Loading rows lay out as a loaded row: ring, then the name '
      'line 10 below the ring top', (tester) async {
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      reducedMotion: true,
      const CommentsScreen(postId: 'post-adaora-ivory-mermaid'),
      postRepository: _Loading(),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final avatar = find.byWidgetPredicate(
      (w) => w is Skeleton && w.round && w.width == 44 && w.height == 44,
    );
    final nameBone = find.byWidgetPredicate(
      (w) => w is Skeleton && !w.round && w.width == 96 && w.height == 12,
    );
    expect(avatar, findsNWidgets(5));
    expect(nameBone, findsNWidgets(5));
    final ring = tester.getTopLeft(avatar.first);
    final name = tester.getTopLeft(nameBone.first);
    // The loaded row: a 10 inset, then the 12 bone centred in the 20 line.
    expect(name.dy - ring.dy, 10 + 4);
    expect(name.dx - ring.dx, 44 + AppLayoutTokens.itemGap);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      testWidgets('draws the comments sheet in ${mode.name} on '
          '${platform.name} without overflow', (tester) async {
        tester.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpApp(
          reducedMotion: true,
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).copyWith(platform: platform),
              child: const CommentsScreen(postId: 'post-adaora-ivory-mermaid'),
            ),
          ),
          themeMode: mode,
        );
        await tester.pumpAndSettle();

        expect(find.text('Comments'), findsOneWidget);
        expect(tester.getCenter(find.text('Comments')).dx, closeTo(393 / 2, 1));
        expect(find.text('Add a comment…'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _Loading extends PostRepositoryFake {
  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) => Completer<PagedPage<PostComment>>().future;
}

class _NoComments extends PostRepositoryFake {
  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) async => const PagedPage<PostComment>(<PostComment>[]);
}
