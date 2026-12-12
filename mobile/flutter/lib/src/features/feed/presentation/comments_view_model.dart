import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/presentation/engagement_actions.dart';
import 'package:apparule/src/features/measurements/data/capture_draft_store.dart'
    show newIdempotencyKey;
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'comments_view_model.g.dart';

/// Top-level comments oldest first, each followed by its replies: the order
/// the post and Reel comment lists draw.
List<PostComment> threadComments(List<PostComment> comments) {
  final topLevel = <PostComment>[
    for (final comment in comments)
      if (comment.parentId == null) comment,
  ];
  final byParent = <String, List<PostComment>>{};
  for (final comment in comments) {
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

/// A comment still being sent shows at once under this id prefix.
const String pendingCommentPrefix = 'pending-';

/// Whether [comment] is the local echo of a send still in flight.
bool isPendingComment(PostComment comment) =>
    comment.id.startsWith(pendingCommentPrefix);

/// C11's ViewModel — a post's comments. Posting appends the viewer's row
/// at once and sends in the background through the `EngagementActions`
/// façade (count ticks up everywhere, a failed send removes the row and
/// the count again); the comment heart flips at once and sends only the
/// wanted state, so rapid taps settle on the last one.
@riverpod
class CommentsViewModel extends _$CommentsViewModel {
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

  @override
  Future<List<PostComment>> build(String postId) =>
      ref.watch(postRepositoryProvider).comments(postId);

  /// MI-18 composer post: the row is on screen before the server answers.
  /// Throws when the send failed, after the row is gone again.
  Future<void> addComment(String body, {String? parentId}) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return;
    final viewer = ref.read(signedInViewerProvider).value;
    final current = state.value;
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
    if (current != null) state = AsyncData(<PostComment>[...current, local]);
    try {
      final saved = await ref
          .read(engagementActionsProvider.notifier)
          .addComment(
            postId,
            trimmed,
            parentId: parentId,
            clientKey: newIdempotencyKey(),
          );
      if (ref.mounted) _swap(local.id, saved);
    } on Object {
      if (ref.mounted) _drop(local.id);
      rethrow;
    }
  }

  /// The comment heart: flips now, sends the wanted state, and returns once
  /// the server has settled (throwing only when the newest tap failed).
  Future<void> toggleCommentLike(String commentId) {
    final row = state.value?.where((c) => c.id == commentId).firstOrNull;
    if (row == null || isPendingComment(row)) return Future<void>.value();
    final on = !row.liked;
    _replace(commentId, (r) => _withLiked(r, on));
    return _likes.request(commentId, on, confirmed: !on);
  }

  static PostComment _withLiked(PostComment row, bool on) => row.liked == on
      ? row
      : row.copyWith(
          liked: on,
          likeCount: (row.likeCount + (on ? 1 : -1)).clamp(0, 1 << 31),
        );

  void _replace(String id, PostComment Function(PostComment) change) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(<PostComment>[
      for (final c in current) c.id == id ? change(c) : c,
    ]);
  }

  void _swap(String pendingId, PostComment saved) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(<PostComment>[
      for (final c in current) c.id == pendingId ? saved : c,
    ]);
  }

  void _drop(String id) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(<PostComment>[
      for (final c in current)
        if (c.id != id) c,
    ]);
  }
}
