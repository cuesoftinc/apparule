import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'post_repository.g.dart';

/// Abstract post/social-graph repository — C2/C3/C4/C11 all operate over
/// this one domain (mobile-implementation.md §3). Engagement calls are
/// real state mutations (like counts move, the follow graph re-derives
/// the feed) — the web mock store's semantics, not static JSON rendering.
abstract class PostRepository {
  /// The home-feed posts (C2): followed designers only, newest first
  /// (web store `feed()` parity).
  Future<List<Post>> homeFeed();

  /// One page of C3 explore: the recency-ordered browse grid, matches of
  /// [query] when it is non-empty, an optional [tag] chip filter, and the
  /// near-me proximity RE-RANKING — city > state > country tiers, never a
  /// hard gate (pages.md B2 [Revised 2026-07-19]). [category] is the
  /// server's (`women`, `men`, `ankara`, `aso_oke` or `lagos`; null for All):
  /// the server filters, so a page is full of the category (R120). [cursor]
  /// is the previous page's `nextCursor`; null opens the first.
  Future<PagedPage<Post>> explorePage({
    String query,
    String? tag,
    String? category,
    bool nearMe,
    String? cursor,
  });

  /// One page of the designers [query] finds (the search's Designers
  /// section).
  Future<PagedPage<DesignerSummary>> designersPage(
    String query, {
    String? cursor,
  });

  /// The designers Home's side column suggests (`GET
  /// /designers/suggested`, web FeedSidebar): designers the viewer does
  /// not follow yet.
  Future<List<DesignerSummary>> suggestedDesigners();

  /// One post by id (C4).
  Future<Post> post(String id);

  /// MI-1/MI-2: sets the viewer's like to [on], idempotently (a repeat
  /// moves nothing), and returns the post as the server now has it.
  Future<Post> setLiked(String id, {required bool on});

  /// MI-3: sets the viewer's save to [on], idempotently.
  Future<Post> setSaved(String id, {required bool on});

  /// Sets the viewer's repost to [on], idempotently.
  Future<Post> setReposted(String id, {required bool on});

  /// Not Interested: hides the post from the viewer's feeds and asks For You
  /// for fewer like it ([on]), or takes that back (Undo); idempotent.
  Future<void> setNotInterested(String id, {required bool on});

  /// Counts one share of a post (the share sheet's send or copy) and returns
  /// the new total.
  Future<int> countShare(String id);

  /// MI-7 follow morph — feed and story rail re-derive from the graph.
  Future<void> setFollow(String username, {required bool follow});

  /// One page of a post's visible comments, oldest first (C11). Replies are
  /// rows of the same list, each after the comment it answers.
  Future<PagedPage<PostComment>> commentsPage(String postId, {String? cursor});

  /// MI-18 composer — appends and bumps the post's comment count (the
  /// web store's unit-gated count==list invariant). [parentId] marks the
  /// row a reply to an existing comment (C11 reply-indent).
  /// A repeat of the same [clientKey] returns the comment already made, so
  /// a retried send never posts twice.
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
    String? clientKey,
  });

  /// C11 comment heart: sets it to [on], idempotently.
  Future<PostComment> setCommentLiked(String commentId, {required bool on});

  /// Deletes a comment (and the replies under it): its author, or the author
  /// of the post, may.
  Future<void> deleteComment(String commentId);

  /// The C9 `/profile/{username}` header — counts derive from the same
  /// follow graph the feed re-derives from (the web store's P1 realism
  /// invariant: the header and the followers sheet never disagree).
  Future<PublicProfile> publicProfile(String username);

  /// Every look of a designer's published grid, newest first, for the
  /// pickers that need the whole list (C9 other; web `postsBy`).
  Future<List<Post>> postsBy(String username);

  /// One page of a designer's published grid, newest first (the profile's
  /// Looks tab).
  Future<PagedPage<Post>> postsPage(String username, {String? cursor});

  /// One page of the viewer's saved grid — viewer-private (pages.md B6
  /// [Decided 2026-07-20]; web `savedPosts`).
  Future<PagedPage<Post>> savedPostsPage({String? cursor});

  /// One page of the posts [username] reposted, newest repost first (the
  /// profile's Reposts tab). Empty when the account reposted nothing.
  Future<PagedPage<Post>> repostsPage(String username, {String? cursor});

  /// One page of the looks that tag [username] (the profile's Tagged tab).
  /// Empty until a designer tags the account.
  Future<PagedPage<Post>> taggedPage(String username, {String? cursor});

  /// Accounts following [username], seed-graph order (C12; web
  /// `followersOf`). Empty for non-designers — nothing throws, so C12
  /// renders its empty copy instead of an error state.
  Future<List<UserSummary>> followersOf(String username);

  /// One page of [followersOf], for the followers list (C12).
  Future<PagedPage<UserSummary>> followersPage(
    String username, {
    String? cursor,
  });

  /// Designers [username] follows (C12; web `followingOf`).
  Future<List<UserSummary>> followingOf(String username);

  /// One page of [followingOf], for the following list (C12).
  Future<PagedPage<UserSummary>> followingPage(
    String username, {
    String? cursor,
  });

  /// Sends the composer's photos up now, once per picked set, so the tag
  /// suggestion can read them and [createPost] with the same [media] reuses
  /// them (web `uploadEarly`). [onSafetyCheckStarting] fires while the safety
  /// check starts after a quiet spell (up to four minutes). Throws the
  /// upload's failure (an `UploadFailure`, or a `MediaRefusedException` the
  /// composer meets again at publish); a failed upload is forgotten, so the
  /// next call sends it again.
  Future<void> uploadEarly(
    List<PostMedia> media, {
    void Function()? onSafetyCheckStarting,
  });

  /// The composer's suggested audience and tags for the photos picked so
  /// far (`POST /posts/tag-suggestions`, R120), read from their first four
  /// and the [caption]. The photos go up first: [createPost] with the same
  /// [media] reuses what was uploaded. A model that is off, slow or wrong
  /// answers [TagSuggestion.none]; a failed call throws, and the composer
  /// carries on without suggestions.
  Future<TagSuggestion> suggestTags({
    required List<PostMedia> media,
    required String caption,
  });

  /// C15 composer publish (web store `createPost` parity, trimmed to the
  /// ratified mobile v1 contract — base price / turnaround stay web-B5-only;
  /// [styleTags] are the audience word first, then the chosen tags, R120):
  /// appends a viewer-authored post at the top of the corpus, so it leads the
  /// C2 feed, the C3 explore grid and the C9 own-profile grid. [media] carries
  /// 1–10 items (the caller validated type/size; the repository re-asserts
  /// the count like the web store's
  /// `validation_failed`); [snapshotSessionId] is the vault's frozen
  /// measurement-snapshot ref when the attach toggle is ON (the fake keeps
  /// it; the toggle is drawn only where the server reports
  /// `posts_snapshot`, which the API does not yet). Throws
  /// [MediaRefusedException] when the upload gate refuses a photo
  /// (docs/flows/upload-gate.md): nothing is published.
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags,
    double? garmentLengthCm,
  });

  /// Sets the garment length of the viewer's own post (`PATCH /posts/{id}`
  /// with `garment_length_cm`, 20 to 300): the 3D garment is drawn again with
  /// it, and the post no longer asks for it. Throws a no-access error on
  /// someone else's post.
  Future<Post> setGarmentLength(String id, double cm);

  /// F3-2: deletes the viewer's own post (`DELETE /posts/{id}`); it leaves
  /// the feed, explore and every profile grid. Throws a no-access
  /// error on someone else's post and a not-found error when it is gone.
  Future<void> deletePost(String id);

  /// Ask our team to look at a photo the gate was unsure about
  /// (`POST /media/appeals`); [appealToken] is the refusal's own. Sent
  /// once: asking again for the same photo is not an error. Throws when
  /// the token is unknown, expired or already answered.
  Future<void> askForReview(String appealToken);
}

/// Overridden per entrypoint (di.dart) — no default implementation exists
/// until the API wave lands `*Remote` (mobile-implementation.md §6).
@Riverpod(keepAlive: true)
PostRepository postRepository(Ref ref) => throw UnimplementedError(
  'postRepository must be overridden with a *Fake or *Remote '
  'implementation (mobile-implementation.md §6)',
);
