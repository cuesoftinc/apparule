import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart'
    show newIdempotencyKey;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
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

/// A comment still being sent shows at once under this id prefix.
const String pendingCommentPrefix = 'pending-';

/// Whether [comment] is the local echo of a send still in flight.
bool isPendingComment(PostComment comment) =>
    comment.id.startsWith(pendingCommentPrefix);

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

  int _sequence = 0;

  late final IntentQueue<bool, PostComment> _likes =
      IntentQueue<bool, PostComment>(
        send: (id, on) => ref
            .read(engagementActionsProvider.notifier)
            .setCommentLiked(id, on: on),
        onConfirmed: (id, on, saved, {required stale}) {
          if (stale || !ref.mounted) return;
          _replace(id, (row) => row.copyWith(likeCount: saved.likeCount));
        },
        onRolledBack: (id, confirmed, error) {
          if (!ref.mounted) return;
          _replace(id, (row) => _withLiked(row, confirmed));
        },
      );

  /// A refresh keeps the comments still being sent.
  @override
  List<PostComment> reconcile(
    List<PostComment> fresh,
    List<PostComment> current,
  ) => <PostComment>[...fresh, ...current.where(isPendingComment)];

  /// MI-18 composer post: the row is on screen before the server answers.
  /// Throws when the send failed, after the row is gone again.
  Future<void> addComment(String body, {String? parentId}) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return;
    final viewer = ref.read(signedInViewerProvider).value;
    final local = PostComment(
      id: '$pendingCommentPrefix${++_sequence}',
      postId: postId,
      author: CommentAuthor(
        id: viewer?.id ?? '',
        username: viewer?.username ?? '',
        avatarUrl: viewer?.avatarUrl,
      ),
      body: trimmed,
      createdAt: DateTime.now().toUtc(),
      parentId: parentId,
    );
    mutate((items) => <PostComment>[...items, local]);
    try {
      final saved = await ref
          .read(engagementActionsProvider.notifier)
          .addComment(
            postId,
            trimmed,
            parentId: parentId,
            clientKey: newIdempotencyKey(),
          );
      if (ref.mounted) _replace(local.id, (_) => saved);
    } on Object {
      if (ref.mounted) {
        mutate(
          (items) => <PostComment>[
            for (final c in items)
              if (c.id != local.id) c,
          ],
        );
      }
      rethrow;
    }
  }

  /// The comment heart: flips now, sends the wanted state, and returns once
  /// the server has settled (throwing only when the newest tap failed).
  Future<void> toggleCommentLike(String commentId) {
    final row = state.value?.items.where((c) => c.id == commentId).firstOrNull;
    if (row == null || isPendingComment(row)) return Future<void>.value();
    final on = !row.liked;
    _replace(commentId, (r) => _withLiked(r, on));
    return _likes.request(commentId, on, confirmed: !on);
  }

  /// Takes the comment (and its replies) off the list at once, then sends the
  /// delete; the rows come back when it fails.
  Future<void> deleteComment(String commentId) async {
    final before = state.value?.items;
    if (before == null) return;
    mutate(
      (items) => <PostComment>[
        for (final c in items)
          if (c.id != commentId && c.parentId != commentId) c,
      ],
    );
    try {
      await ref
          .read(engagementActionsProvider.notifier)
          .deleteComment(postId, commentId);
    } on Object {
      if (ref.mounted) mutate((_) => before);
      rethrow;
    }
  }

  static PostComment _withLiked(PostComment row, bool on) => row.liked == on
      ? row
      : row.copyWith(
          liked: on,
          likeCount: (row.likeCount + (on ? 1 : -1)).clamp(0, 1 << 31),
        );

  void _replace(String id, PostComment Function(PostComment) change) => mutate(
    (items) => <PostComment>[
      for (final c in items) c.id == id ? change(c) : c,
    ],
  );
}
