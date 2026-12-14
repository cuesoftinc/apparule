import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_engagement_overlay.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/gated_post_repository.dart';
import '../../../../helpers/in_memory_persistence.dart';

const _postId = 'post-adaora-lace-aso-ebi';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GatedPostRepository repository;
  late ProviderContainer container;
  late Post raw;

  EngagementActions actions() =>
      container.read(engagementActionsProvider.notifier);

  /// The post as the viewer sees it: the raw read plus the local overlay.
  Post shown([Post? base]) => withLocalEngagement(
    base ?? raw,
    container.read(postEngagementOverlayProvider),
  );

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  setUp(() async {
    repository = GatedPostRepository();
    container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        postRepository: repository,
      ),
    );
    addTearDown(container.dispose);
    raw = await container.read(postDetailViewModelProvider(_postId).future);
  });

  group('like', () {
    test('colours and counts before the server answers', () async {
      final sending = actions().setLiked(raw, on: true);

      expect(shown().liked, isTrue);
      expect(shown().likeCount, raw.likeCount + 1);
      expect(
        repository.sent,
        <String>['like:true'],
        reason: 'the request left at once and the server has not answered',
      );
      await flush();

      repository.open();
      await sending;
      final fresh = await container.read(
        postDetailViewModelProvider(_postId).future,
      );
      expect(fresh.liked, isTrue);
      expect(fresh.likeCount, raw.likeCount + 1);
      expect(
        shown(fresh).likeCount,
        raw.likeCount + 1,
        reason: 'the refetched server count wins without a double count',
      );
    });

    test('a failure puts the colour and the count back', () async {
      repository.failAfterGate = Exception('500');
      final sending = actions().setLiked(raw, on: true);
      expect(shown().liked, isTrue);

      repository.open();
      await expectLater(sending, throwsException);

      expect(shown().liked, isFalse);
      expect(shown().likeCount, raw.likeCount);
    });

    test('like, unlike, like settles liked with one request', () async {
      final taps = <Future<void>>[
        actions().setLiked(raw, on: true),
        actions().setLiked(raw, on: false),
        actions().setLiked(raw, on: true),
      ];
      expect(shown().liked, isTrue);
      expect(shown().likeCount, raw.likeCount + 1);

      repository.open();
      await Future.wait(taps);

      expect(repository.sent, <String>['like:true']);
      final fresh = await container.read(
        postDetailViewModelProvider(_postId).future,
      );
      expect(fresh.liked, isTrue);
      expect(fresh.likeCount, raw.likeCount + 1);
    });

    test('like then unlike ends unliked on the server', () async {
      final taps = <Future<void>>[
        actions().setLiked(raw, on: true),
        actions().setLiked(raw, on: false),
      ];
      expect(shown().liked, isFalse);
      expect(shown().likeCount, raw.likeCount);

      repository.open();
      await Future.wait(taps);

      expect(repository.sent, <String>['like:true', 'like:false']);
      final fresh = await container.read(
        postDetailViewModelProvider(_postId).future,
      );
      expect(fresh.liked, isFalse);
      expect(fresh.likeCount, raw.likeCount);
    });

    test('taps then a failure return to the last confirmed value', () async {
      repository.failAfterGate = Exception('500');
      final first = actions().setLiked(raw, on: true);
      final second = actions().setLiked(raw, on: false);
      final third = actions().setLiked(raw, on: true);
      expect(shown().liked, isTrue);

      repository.open();
      await first;
      await second;
      await expectLater(third, throwsException);

      expect(shown().liked, isFalse);
      expect(shown().likeCount, raw.likeCount);
      expect(repository.sent, <String>['like:true']);
    });
  });

  group('counts agree on every surface', () {
    test('the feed copy and the detail copy move together', () async {
      final feedPages = await container.read(
        homeFeedListProvider(FeedTab.following).future,
      );
      final feedCopy = feedPages.items
          .whereType<FeedPostItem>()
          .map((item) => item.post)
          .firstWhere((post) => post.id == _postId);
      expect(feedCopy.likeCount, raw.likeCount);

      final sending = actions().setLiked(raw, on: true);
      final onFeed = shown(feedCopy);
      final onDetail = shown(raw);
      expect(onFeed.likeCount, onDetail.likeCount);
      expect(onFeed.liked, onDetail.liked);
      expect(onFeed.likeCount, raw.likeCount + 1);

      repository.open();
      await sending;
    });

    test('save and repost flip and count the same way', () async {
      final taps = <Future<void>>[
        actions().setSaved(raw, on: true),
        actions().setReposted(raw, on: true),
      ];
      expect(shown().saved, isTrue);
      expect(shown().saveCount, raw.saveCount + 1);
      expect(shown().reposted, isTrue);
      expect(shown().repostCount, raw.repostCount + 1);

      repository.open();
      await Future.wait(taps);
      expect(
        repository.sent,
        containsAll(<String>['save:true', 'repost:true']),
      );
    });
  });

  group('comments', () {
    Future<List<PostComment>> comments() async =>
        (await container.read(commentsViewModelProvider(_postId).future)).items;

    test('the row and the count appear before the send lands', () async {
      final before = await comments();
      container
          .read(postEngagementOverlayProvider.notifier)
          .noteCommentBase(raw);

      final sending = container
          .read(commentsViewModelProvider(_postId).notifier)
          .addComment('Beautiful drape!');

      final during = container
          .read(commentsViewModelProvider(_postId))
          .value!
          .items;
      expect(during.length, before.length + 1);
      expect(during.last.body, 'Beautiful drape!');
      expect(isPendingComment(during.last), isTrue);
      expect(shown().commentCount, raw.commentCount + 1);

      repository.open();
      await sending;
      final after = container
          .read(commentsViewModelProvider(_postId))
          .value!
          .items;
      expect(after.length, before.length + 1);
      expect(isPendingComment(after.last), isFalse);
      expect(after.last.body, 'Beautiful drape!');
    });

    test('a failed send removes the row and the count again', () async {
      final before = await comments();
      container
          .read(postEngagementOverlayProvider.notifier)
          .noteCommentBase(raw);
      repository.failAfterGate = Exception('500');

      final sending = container
          .read(commentsViewModelProvider(_postId).notifier)
          .addComment('Lost');
      expect(shown().commentCount, raw.commentCount + 1);

      repository.open();
      await expectLater(sending, throwsException);

      final after = container
          .read(commentsViewModelProvider(_postId))
          .value!
          .items;
      expect(after.length, before.length);
      expect(shown().commentCount, raw.commentCount);
    });

    test('the comment heart is instant and rapid taps settle', () async {
      final before = await comments();
      final target = before.firstWhere((c) => !c.liked);
      final model = container.read(commentsViewModelProvider(_postId).notifier);

      final taps = <Future<void>>[
        model.toggleCommentLike(target.id),
        model.toggleCommentLike(target.id),
        model.toggleCommentLike(target.id),
      ];
      final during = container
          .read(commentsViewModelProvider(_postId))
          .value!
          .items
          .firstWhere((c) => c.id == target.id);
      expect(during.liked, isTrue);
      expect(during.likeCount, target.likeCount + 1);

      repository.open();
      await Future.wait(taps);
      expect(repository.sent, <String>['commentLike:true']);
    });
  });

  group('follow', () {
    const designer = 'iyabo.asooke';

    test('flips before the server answers; follow, unfollow, follow '
        'sends follow once', () async {
      final graph = container.read(followGraphControllerProvider.notifier);
      final taps = <Future<void>>[
        graph.setFollow(designer, follow: true),
        graph.setFollow(designer, follow: false),
        graph.setFollow(designer, follow: true),
      ];
      expect(container.read(followGraphControllerProvider)[designer], isTrue);

      repository.open();
      await Future.wait(taps);
      expect(repository.sent, <String>['follow:$designer:true']);
    });

    test('a failure rolls the overlay back', () async {
      repository.failAfterGate = Exception('500');
      final sending = container
          .read(followGraphControllerProvider.notifier)
          .setFollow(designer, follow: true);
      expect(container.read(followGraphControllerProvider)[designer], isTrue);

      repository.open();
      await expectLater(sending, throwsException);
      expect(container.read(followGraphControllerProvider)[designer], isFalse);
    });
  });
}
