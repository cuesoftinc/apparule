import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_engagement_overlay.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'engagement_actions.g.dart';

/// The engagement mutation façade (the interaction audit's CLASS 1 lock):
/// every like/save/comment/publish mutation on the post corpus routes
/// through here, and ONLY here — `ref.invalidate` on engagement surfaces
/// outside this façade is banned.
///
/// DECLARED invalidation fan-out (once a post's sends settle, not per tap) —
/// like/save/repost/comment ⇒
///   · [homeFeedListProvider] (the Home list, every tab),
///   · [postDetailViewModelProvider] for the mutated post (C4),
///   · [profileViewModelProvider] (C9 liked/saved grids).
/// DECLARED create fan-out — the C15 publish ⇒
///   · [homeFeedListProvider] (the Home list, every tab),
///   · [exploreViewModelProvider] (the whole family — C3's recency grid),
///   · [profileViewModelProvider] (the C9 own-profile grid + posts count);
/// no [postDetailViewModelProvider] member exists for a brand-new id.
/// DECLARED delete fan-out — the F3-2 delete ⇒ the create surfaces plus
/// [postDetailViewModelProvider] for the deleted post.
/// The two-surface contract test pins both lists; extending a fan-out
/// means extending the test.
///
/// Rationale: the shell keeps every branch mounted and Riverpod 3 pauses
/// (never disposes) their subscriptions, so a mutation that invalidates
/// only its own provider leaves sibling tabs stale for the whole session
/// (D01/D33 — the "works in tests, broken on device" class). keepAlive
/// for the ratified orchestration reason: a read-only controller must
/// not unmount its Ref across the repository await.
@Riverpod(keepAlive: true)
class EngagementActions extends _$EngagementActions {
  @override
  void build() {}

  late final IntentQueue<bool, Post> _queue = IntentQueue<bool, Post>(
    send: (key, on) {
      final (kind, postId) = _split(key);
      final repository = ref.read(postRepositoryProvider);
      return switch (kind) {
        EngagementKind.like => repository.setLiked(postId, on: on),
        EngagementKind.save => repository.setSaved(postId, on: on),
        EngagementKind.repost => repository.setReposted(postId, on: on),
      };
    },
    onConfirmed: (key, on, post, {required stale}) {
      final (kind, postId) = _split(key);
      ref
          .read(postEngagementOverlayProvider.notifier)
          .confirm(postId, kind, value: on);
    },
    onRolledBack: (key, confirmed, error) {
      final (kind, postId) = _split(key);
      ref
          .read(postEngagementOverlayProvider.notifier)
          .rollBack(postId, kind, to: confirmed);
    },
    onIdle: (key) => _fanOut(_split(key).$2),
  );

  static String _key(EngagementKind kind, String postId) =>
      '${kind.name}:$postId';

  static (EngagementKind, String) _split(String key) {
    final cut = key.indexOf(':');
    return (
      EngagementKind.values.byName(key.substring(0, cut)),
      key.substring(cut + 1),
    );
  }

  /// Flips [kind] on [raw] to [on] THIS frame on every surface that draws
  /// the post, then sends the wanted value in the background. Rapid taps
  /// coalesce to the last value; the future completes when the server has
  /// settled and throws only when the newest tap failed (the surface has
  /// already rolled back by then).
  Future<void> _set(Post raw, EngagementKind kind, {required bool on}) {
    final confirmed = ref
        .read(postEngagementOverlayProvider.notifier)
        .intend(raw, kind, on: on);
    return _queue.request(_key(kind, raw.id), on, confirmed: confirmed);
  }

  /// MI-1/MI-2 like: [raw] is the post as the server last showed it.
  Future<void> setLiked(Post raw, {required bool on}) =>
      _set(raw, EngagementKind.like, on: on);

  /// MI-3 save.
  Future<void> setSaved(Post raw, {required bool on}) =>
      _set(raw, EngagementKind.save, on: on);

  /// Repost.
  Future<void> setReposted(Post raw, {required bool on}) =>
      _set(raw, EngagementKind.repost, on: on);

  /// One more share of the post, counted when the share sheet sends or copies.
  Future<void> countShare(String postId) async {
    await ref.read(postRepositoryProvider).countShare(postId);
    _fanOut(postId);
  }

  /// MI-18 comment post: the count ticks up at once and ticks back when
  /// the send fails. [clientKey] makes a retried send post once. [parentId]
  /// threads a reply under its parent row (C11 reply-indent, D27).
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
    String? clientKey,
  }) async {
    final overlay = ref.read(postEngagementOverlayProvider.notifier)
      ..addComments(postId, 1);
    try {
      final comment = await ref
          .read(postRepositoryProvider)
          .addComment(postId, body, parentId: parentId, clientKey: clientKey);
      _fanOut(postId);
      return comment;
    } on Object {
      overlay.addComments(postId, -1);
      rethrow;
    }
  }

  /// Deletes a comment; the post's count and lists read again once it is gone.
  Future<void> deleteComment(String postId, String commentId) async {
    await ref.read(postRepositoryProvider).deleteComment(commentId);
    _fanOut(postId);
  }

  /// C11 comment heart, sent as the wanted state.
  Future<PostComment> setCommentLiked(String commentId, {required bool on}) =>
      ref.read(postRepositoryProvider).setCommentLiked(commentId, on: on);

  /// The C15 composer publish — creates the post, then every surface
  /// that derives from the post corpus re-derives (the declared create
  /// fan-out above). Returns the created post for the caller's
  /// success handoff (the composer navigates to the feed it now leads).
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags = const <String>[],
  }) async {
    final post = await ref
        .read(postRepositoryProvider)
        .createPost(
          caption: caption,
          media: media,
          snapshotSessionId: snapshotSessionId,
          styleTags: styleTags,
        );
    ref
      ..invalidate(homeFeedListProvider)
      ..invalidate(exploreViewModelProvider)
      ..invalidate(profileViewModelProvider);
    return post;
  }

  /// A delete cannot be taken back, so it goes through the same intent seam
  /// as the likes but stays pending: the post is on every list until the API
  /// confirms, a repeated confirm joins the send in flight, and a failure
  /// leaves the post and throws.
  late final IntentQueue<bool, void> _deleteQueue = IntentQueue<bool, void>(
    send: (postId, _) => ref.read(postRepositoryProvider).deletePost(postId),
    onConfirmed: (postId, _, _, {required stale}) => ref
      ..invalidate(homeFeedListProvider)
      ..invalidate(exploreViewModelProvider)
      ..invalidate(postDetailViewModelProvider(postId))
      ..invalidate(profileViewModelProvider),
  );

  /// F3-2 delete — the author's post is gone, then every surface that
  /// lists it re-derives (the declared delete fan-out above). The
  /// post's own detail provider is invalidated too: nothing reads it
  /// once the screen pops, and a listener sees the post as gone.
  Future<void> deletePost(String postId) =>
      _deleteQueue.request(postId, true, confirmed: false);

  /// Send a photo the upload gate was unsure about to our team
  /// (docs/flows/upload-gate.md). Nothing derived from the post corpus
  /// changes, so nothing re-derives.
  Future<void> askForReview(String appealToken) =>
      ref.read(postRepositoryProvider).askForReview(appealToken);

  void _fanOut(String postId) {
    ref
      ..invalidate(homeFeedListProvider)
      ..invalidate(postDetailViewModelProvider(postId))
      ..invalidate(profileViewModelProvider);
  }
}
