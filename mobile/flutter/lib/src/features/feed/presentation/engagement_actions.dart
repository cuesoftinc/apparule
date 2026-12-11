import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'engagement_actions.g.dart';

/// The engagement mutation façade (the interaction audit's CLASS 1 lock):
/// every like/save/comment/publish mutation on the post corpus routes
/// through here, and ONLY here — `ref.invalidate` on engagement surfaces
/// outside this façade is banned.
///
/// DECLARED invalidation fan-out — like/save/comment ⇒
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

  /// MI-1/MI-2 like toggle — returns the updated post for the caller's
  /// local echo; every declared surface re-derives.
  Future<Post> toggleLike(String postId) async {
    final updated = await ref.read(postRepositoryProvider).toggleLike(postId);
    _fanOut(postId);
    return updated;
  }

  /// MI-3 save toggle.
  Future<Post> toggleSave(String postId) async {
    final updated = await ref.read(postRepositoryProvider).toggleSave(postId);
    _fanOut(postId);
    return updated;
  }

  /// Repost toggle.
  Future<Post> toggleRepost(String postId) async {
    final updated = await ref.read(postRepositoryProvider).toggleRepost(postId);
    _fanOut(postId);
    return updated;
  }

  /// One more share of the post, counted when the share sheet sends or copies.
  Future<void> countShare(String postId) async {
    await ref.read(postRepositoryProvider).countShare(postId);
    _fanOut(postId);
  }

  /// MI-18 comment post — the count echoes into C2's "View all N
  /// comments" and C4 beneath the sheet (D33). [parentId] threads a
  /// reply under its parent row (C11 reply-indent, D27).
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
  }) async {
    final comment = await ref
        .read(postRepositoryProvider)
        .addComment(postId, body, parentId: parentId);
    _fanOut(postId);
    return comment;
  }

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

  /// F3-2 delete — the author's post is gone, then every surface that
  /// lists it re-derives (the declared delete fan-out above). The
  /// post's own detail provider is invalidated too: nothing reads it
  /// once the screen pops, and a listener sees the post as gone.
  Future<void> deletePost(String postId) async {
    await ref.read(postRepositoryProvider).deletePost(postId);
    ref
      ..invalidate(homeFeedListProvider)
      ..invalidate(exploreViewModelProvider)
      ..invalidate(postDetailViewModelProvider(postId))
      ..invalidate(profileViewModelProvider);
  }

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
