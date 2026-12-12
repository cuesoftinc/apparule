import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Top-level comments oldest first, each followed by its replies: the order
/// the post and Reel comment lists draw.
List<PostComment> threadComments(List<PostComment> comments) {
  // The API's own order, so a comment posted from this phone sits where the
  // server will list it once the pages around it load.
  final ordered = <PostComment>[...comments]
    ..sort((a, b) {
      final byTime = a.createdAt.compareTo(b.createdAt);
      return byTime != 0 ? byTime : a.id.compareTo(b.id);
    });
  final topLevel = <PostComment>[
    for (final comment in ordered)
      if (comment.parentId == null) comment,
  ];
  final byParent = <String, List<PostComment>>{};
  for (final comment in ordered) {
    if (comment.parentId case final parent?) {
      byParent.putIfAbsent(parent, () => <PostComment>[]).add(comment);
    }
  }
  return <PostComment>[
    for (final parent in topLevel) ...<PostComment>[
      parent,
      ...byParent[parent.id] ?? const <PostComment>[],
    ],
  ];
}

/// [comments] without the ones the blocked accounts wrote and the replies
/// under them.
List<PostComment> withoutBlockedComments(
  List<PostComment> comments,
  bool Function(String username) blocked,
) {
  final gone = <String>{
    for (final c in comments)
      if (blocked(c.author.username)) c.id,
  };
  return <PostComment>[
    for (final c in comments)
      if (!gone.contains(c.id) && !gone.contains(c.parentId)) c,
  ];
}

/// [pages] without the comments the blocked accounts wrote and the replies
/// under them, at once, whatever the re-read has reached.
AsyncValue<PagedState<PostComment>> commentPagesWithoutBlocked(
  AsyncValue<PagedState<PostComment>> pages,
  Set<String> hidden,
) => withoutBlocked<PagedState<PostComment>>(
  pages,
  hidden,
  (data, blocked) =>
      data.copyWith(items: withoutBlockedComments(data.items, blocked)),
);

/// C11's ViewModel: a post's (or Reel's) comments, oldest first, a page at a
/// time. Posting appends through the `EngagementActions` façade (which keeps
/// count == list at the repository and fans out to C2/C4/C9 — D33), echoing
/// the returned row at the end of what is loaded so the sheet never
/// refetches under the composer; the rows around it sort in as pages load.
// ignore: specify_nonobvious_property_types, the family type is not exported.
final commentsViewModelProvider = AsyncNotifierProvider.autoDispose
    .family<CommentsViewModel, PagedState<PostComment>, String>(
      CommentsViewModel.new,
    );

class CommentsViewModel extends PagedNotifier<PostComment> {
  CommentsViewModel(this.postId);

  final String postId;

  @override
  Future<PagedPage<PostComment>> fetchPage(String? cursor) =>
      ref.read(postRepositoryProvider).commentsPage(postId, cursor: cursor);

  @override
  Object keyOf(PostComment item) => item.id;

  /// MI-18 composer post — the fake answers instantly, so the appended
  /// row IS the optimistic echo.
  Future<void> addComment(String body, {String? parentId}) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return;
    final comment = await ref
        .read(engagementActionsProvider.notifier)
        .addComment(postId, trimmed, parentId: parentId);
    mutate((items) => <PostComment>[...items, comment]);
  }

  Future<void> toggleCommentLike(String commentId) async {
    final updated = await ref
        .read(postRepositoryProvider)
        .toggleCommentLike(commentId);
    mutate(
      (items) => <PostComment>[
        for (final comment in items)
          comment.id == updated.id ? updated : comment,
      ],
    );
  }
}
