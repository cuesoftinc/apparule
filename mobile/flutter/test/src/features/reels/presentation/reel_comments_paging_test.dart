import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:flutter/material.dart' show Scaffold, Size;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

const String _reel = 'post-adaora-ivory-mermaid';

/// A Reel with 45 comments, oldest first, served 20 at a time.
class _Commented extends PostRepositoryFake {
  _Commented(this.source);

  final PagedSource source;

  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) => source.serve(<PostComment>[
    for (var i = 0; i < 45; i++)
      PostComment(
        id: 'c$i',
        postId: _reel,
        author: CommentAuthor(id: 'a$i', username: 'commenter$i'),
        body: 'Reel comment $i',
        createdAt: DateTime.utc(2026).add(Duration(minutes: i)),
      ),
  ], cursor);
}

void main() {
  pagedListTests(
    list: 'the Reel comments list',
    newSource: PagedSource.new,
    rowText: (i) => 'Reel comment $i',
    open: (tester, source) async {
      tester.view
        ..physicalSize = const Size(390, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        Scaffold(
          body: ReelCommentsSheet(
            reelId: _reel,
            now: DateTime.utc(2026, 12, 5, 9),
            panel: true,
          ),
        ),
        postRepository: _Commented(source),
        reducedMotion: true,
      );
      await settle(tester);
    },
  );
}
