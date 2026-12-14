import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';

/// A fake whose post read is refused (blocked, removed or made private).
class _Closed extends PostRepositoryFake {
  @override
  Future<Post> post(String id) async => throw NoAccessError('closed');
}

/// A fake whose post read answers a Reel, as `GET /posts/{id}` does for a
/// Reel or a replay id.
class _ReelAsPost extends PostRepositoryFake {
  @override
  Future<Post> post(String id) async =>
      (await super.post('post-iyabo-agbada-royal')).copyWith(
        id: id,
        reel: true,
      );
}

/// Post Detail over the seeded fake: the Feed Post card, like mutation shared
/// with the repository, comments entry and composer, Request in the ⋯ sheet
/// → C5. 390px width.
void main() {
  Future<void> bootToPost(
    WidgetTester tester, {
    PostRepositoryFake? postRepository,
    String postId = 'post-iyabo-agbada-royal',
    String? region,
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
      overrides: <Override>[
        if (region != null) deviceRegionProvider.overrideWithValue(region),
      ],
    );
    routerOf(tester).go(PostDetailRoute(id: postId).location);
    await tester.pumpAndSettle();
  }

  testWidgets('a post the engine refuses shows Post · No Access', (
    tester,
  ) async {
    await bootToPost(tester, postRepository: _Closed());

    expect(find.text('This post isn’t available'), findsOneWidget);
    expect(
      find.text('It may have been removed or made private.'),
      findsOneWidget,
    );
    expect(find.text('Back to Home'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
  });

  testWidgets('a post priced in pounds also reads in naira, with its counts', (
    tester,
  ) async {
    await bootToPost(tester, postId: 'post-ifeoma-lace-gown', region: 'NG');

    expect(find.text('£1,850'), findsOneWidget);
    expect(find.text('about ₦3.1m'), findsOneWidget);
    expect(find.bySemanticsLabel('Repost'), findsOneWidget);
    expect(find.bySemanticsLabel('Share'), findsOneWidget);
  });

  testWidgets("a converted price follows the phone's region", (tester) async {
    await bootToPost(tester, postId: 'post-ifeoma-lace-gown', region: 'US');

    expect(find.text('£1,850'), findsOneWidget);
    expect(find.text(r'about $2k'), findsOneWidget);
    expect(find.text('about ₦3.1m'), findsNothing);
  });

  testWidgets('reposting counts on the post and sharing is counted', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);

    await tester.tap(find.bySemanticsLabel('Repost'));
    await tester.pumpAndSettle();
    final post = await repository.post('post-iyabo-agbada-royal');
    expect(post.reposted, isTrue);
    expect(post.repostCount, 7);

    expect(await repository.countShare('post-iyabo-agbada-royal'), 21);
  });

  testWidgets('liking on C4 mutates the same repository truth C2 reads', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);

    await tester.tap(find.bySemanticsLabel('Like'));
    await tester.pumpAndSettle();
    expect(find.text('28'), findsOneWidget);

    final post = await repository.post('post-iyabo-agbada-royal');
    expect(post.liked, isTrue);
    expect(post.likeCount, 28);
  });

  testWidgets('the composer posts a comment and the count follows', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);

    await tester.enterText(find.byType(TextField), 'Beautiful work');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Post comment'));
    await tester.pumpAndSettle();

    expect(find.text('View all 5 comments'), findsOneWidget);
    final comments = (await repository.commentsPage(
      'post-iyabo-agbada-royal',
    )).items;
    expect(comments.last.body, 'Beautiful work');
  });

  testWidgets('the header identity opens the designer C9 profile', (
    tester,
  ) async {
    await bootToPost(tester);
    final designer = (await PostRepositoryFake().post(
      'post-iyabo-agbada-royal',
    )).designer.displayName;

    // The header ring opens the designer profile.
    await tester.tap(find.bySemanticsLabel(designer).first);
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

  testWidgets(
    'Request This Outfit in the ⋯ sheet hands off to the C5 stepper',
    (tester) async {
      await bootToPost(tester);

      await tester.tap(find.bySemanticsLabel('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Request This Outfit').last);
      await tester.pumpAndSettle();

      expect(find.byType(RequestStepperScreen), findsOneWidget);
      expect(find.text('New Request · 1 of 3'), findsOneWidget);
    },
  );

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

  testWidgets('the post header ⋯ opens the post options sheet', (tester) async {
    await bootToPost(tester);

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();

    expect(find.text('Post Options'), findsOneWidget);
  });

  testWidgets('Not Interested hides the post at once, offers Undo, and Undo '
      'brings it back', (tester) async {
    final repository = PostRepositoryFake();
    await bootToPost(tester, postRepository: repository);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ApparuleApp)),
    );
    const id = 'post-iyabo-agbada-royal';

    await tester.tap(find.bySemanticsLabel('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not Interested'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(container.read(notInterestedPostsProvider), contains(id));
    expect(find.text('Post hidden. You’ll see fewer like it.'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(repository.notInterestedPostIds, contains(id));

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(container.read(notInterestedPostsProvider), isNot(contains(id)));
    expect(repository.notInterestedPostIds, isEmpty);
  });

  // `/p/{reel id}` links, a like or a comment on a Reel and a shared Reel all
  // reach `/post/{id}`: the Reel plays, never an empty post.
  testWidgets('a Reel reached through /post/{id} plays in the Reels player', (
    tester,
  ) async {
    final reel = (await ReelRepositoryFake().reelsPage()).items.first;
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: _ReelAsPost(),
    );
    routerOf(tester).go(PostDetailRoute(id: reel.id).location);
    // The Reel's track repeats, so never settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final player = tester.widget<ReelsScreen>(find.byType(ReelsScreen));
    expect(player.initialReelId, reel.id);
    expect(player.standalone, isTrue);
    expect(find.byType(PostFeedCard), findsNothing);
  });
}
