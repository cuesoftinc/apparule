import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';

/// C4 over the seeded fake: full anatomy, like mutation shared with the
/// repository, comments entry, pinned Request CTA → C5. 390px width.
void main() {
  Future<void> bootToPost(
    WidgetTester tester, {
    PostRepositoryFake? postRepository,
    String postId = 'post-iyabo-agbada-royal',
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: postRepository,
    );
    routerOf(tester).go(PostDetailRoute(id: postId).location);
    await tester.pumpAndSettle();
  }

  testWidgets('renders the post anatomy from seed', (tester) async {
    await bootToPost(tester);

    expect(find.text('Post'), findsOneWidget);
    expect(find.text('iyabo.asooke'), findsOneWidget);
    expect(find.text('Made to Measure'), findsOneWidget);
    expect(find.text('₦55,000'), findsOneWidget);
    expect(find.text('27 likes'), findsOneWidget);
    expect(find.text('View all 4 comments'), findsOneWidget);
    expect(find.text('Request This Outfit'), findsOneWidget);
  });

  testWidgets('liking on C4 mutates the same repository truth C2 reads', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);

    await tester.tap(find.bySemanticsLabel('Like'));
    await tester.pumpAndSettle();
    expect(find.text('28 likes'), findsOneWidget);

    final post = await repository.post('post-iyabo-agbada-royal');
    expect(post.liked, isTrue);
    expect(post.likeCount, 28);
  });

  testWidgets('the header identity opens the designer C9 profile', (
    tester,
  ) async {
    await bootToPost(tester);

    // Web PostDetailView parity: header (and caption) username link the
    // designer profile — the live-QA sweep wired the shared PostCard.
    await tester.tap(find.bySemanticsLabel('View iyabo.asooke profile').first);
    await tester.pumpAndSettle();

    final profile = tester.widget<PublicProfileScreen>(
      find.byType(PublicProfileScreen),
    );
    expect(profile.username, 'iyabo.asooke');
  });

  testWidgets('the comments entry opens the C11 sheet', (tester) async {
    await bootToPost(tester);

    await tester.tap(find.text('View all 4 comments'));
    await tester.pumpAndSettle();

    expect(find.byType(CommentsScreen), findsOneWidget);
  });

  testWidgets('the pinned CTA hands off to the C5 stepper', (tester) async {
    await bootToPost(tester);

    await tester.tap(find.text('Request This Outfit'));
    await tester.pumpAndSettle();

    expect(find.byType(RequestStepperScreen), findsOneWidget);
    expect(find.text('New Request · 1 of 3'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToPost(tester);
    await expectContentClearOfTopInsets(tester);
  });

  testWidgets('a double tap on the photo likes it (MI-1)', (tester) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);

    await tester.tapAt(const Offset(120, 300));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(const Offset(120, 300));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    final post = await repository.post('post-iyabo-agbada-royal');
    expect(post.liked, isTrue);
  });

  testWidgets('the top-bar ⋯ opens the post options sheet', (tester) async {
    await bootToPost(tester);

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();

    expect(find.text('Post Options'), findsOneWidget);
  });

  testWidgets('a look with several photos shows page dots', (tester) async {
    await bootToPost(tester, postId: 'post-adaora-blush-ballgown');

    expect(find.bySemanticsLabel('1 / 2'), findsOneWidget);
  });

  for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      testWidgets('draws the post in ${mode.name} on ${platform.name} '
          'without overflow', (tester) async {
        tester.view
          ..physicalSize = const Size(393, 852)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpApp(
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).copyWith(platform: platform),
              child: const PostDetailScreen(postId: 'post-iyabo-agbada-royal'),
            ),
          ),
          themeMode: mode,
        );
        await tester.pumpAndSettle();

        expect(find.text('Request This Outfit'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
