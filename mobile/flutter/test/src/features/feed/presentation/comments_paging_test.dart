import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:flutter/material.dart' show Scaffold, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

const String _post = 'post-adaora-ivory-mermaid';

/// A post with 45 comments, oldest first, served 20 at a time.
class _Commented extends PostRepositoryFake {
  _Commented(this.source);

  final PagedSource source;

  static final List<PostComment> comments = <PostComment>[
    for (var i = 0; i < 45; i++)
      PostComment(
        id: 'c$i',
        postId: _post,
        author: CommentAuthor(id: 'a$i', username: 'commenter$i'),
        body: 'Comment $i',
        createdAt: DateTime.utc(2026).add(Duration(minutes: i)),
      ),
  ];

  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) => source.serve(comments, cursor);
}

Future<void> _open(WidgetTester tester, PagedSource source) async {
  tester.view
    ..physicalSize = const Size(390, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const Scaffold(body: CommentsPanel(postId: _post)),
    postRepository: _Commented(source),
    reducedMotion: true,
  );
  await settle(tester);
}

void main() {
  pagedListTests(
    list: 'the comments list',
    newSource: PagedSource.new,
    rowText: (i) => 'Comment $i',
    open: _open,
  );

  testWidgets('a comment posted lands at the end, under the pages loaded', (
    tester,
  ) async {
    final source = PagedSource();
    await _open(tester, source);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(CommentsPanel)),
    );

    await container
        .read(commentsViewModelProvider(_post).notifier)
        .addComment('Posted just now');

    final items = container.read(commentsViewModelProvider(_post)).value!.items;
    expect(items.last.body, 'Posted just now');
    expect(items, hasLength(21));
    expect(
      threadComments(items).last.body,
      'Posted just now',
      reason: 'the newest comment sorts last once the rows around it load',
    );
  });
}
