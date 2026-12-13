import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(String id, String by) => Post(
  id: id,
  designer: PostDesigner(id: 'd-$by', username: by, displayName: by),
  caption: 'look $id',
  styleTags: const <String>[],
  media: const <PostMedia>[],
  likeCount: 0,
  commentCount: 0,
  createdAt: DateTime.utc(2026, 12),
  currency: 'USD',
);

PostComment _comment(String id, String by, {String? parent}) => PostComment(
  id: id,
  postId: 'p1',
  author: CommentAuthor(id: 'acct-$by', username: by),
  body: 'body $id',
  createdAt: DateTime.utc(2026, 12),
  parentId: parent,
);

/// A block cuts the person from every list already on screen before any
/// re-read lands, and keeps them out when the re-read fails.
void main() {
  test('the set follows block and unblock, in lower case', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(blockedAuthorsProvider.notifier)
      ..block('Apparule');
    expect(container.read(blockedAuthorsProvider), {'apparule'});
    notifier.unblock('APPARULE');
    expect(container.read(blockedAuthorsProvider), isEmpty);
  });

  test('withoutBlocked cuts data, whatever state the list is in', () {
    List<int> drop(List<int> data, bool Function(String) blocked) => [
      for (final n in data)
        if (!blocked('u$n')) n,
    ];
    const hidden = {'u2'};
    expect(
      withoutBlocked<List<int>>(
        const AsyncData(<int>[1, 2, 3]),
        hidden,
        drop,
      ).value,
      [1, 3],
    );
    expect(
      withoutBlocked<List<int>>(
        const AsyncData(<int>[1, 2]),
        const {},
        drop,
      ).value,
      [1, 2],
    );
    expect(
      withoutBlocked<List<int>>(
        const AsyncLoading<List<int>>(),
        hidden,
        drop,
      ).hasValue,
      isFalse,
    );
  });

  test('a blocked person leaves the comments with the replies under them', () {
    final comments = [
      _comment('c1', 'ada'),
      _comment('c2', 'apparule'),
      _comment('c3', 'ada', parent: 'c2'),
      _comment('c4', 'ada', parent: 'c1'),
    ];
    final kept = withoutBlockedComments(
      comments,
      (name) => name == 'apparule',
    );
    expect(kept.map((c) => c.id), ['c1', 'c4']);
  });

  test('the Home list drops the blocked account at once', () {
    final pages = PagedState<FeedItem>(
      items: <FeedItem>[
        FeedPostItem(_post('p1', 'apparule')),
        FeedPostItem(_post('p2', 'ada')),
      ],
      nextCursor: '1',
    );
    final cut = homeFeedWithoutBlocked(AsyncData(pages), {'apparule'}).value!;
    expect(
      [for (final i in cut.items) (i as FeedPostItem).post.designer.username],
      ['ada'],
    );
    expect(cut.hasMore, isTrue);
  });
}
