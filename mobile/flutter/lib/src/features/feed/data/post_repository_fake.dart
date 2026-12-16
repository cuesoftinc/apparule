import 'dart:math' show max;

import 'package:apparule/src/core/data/api_errors.dart' show NoAccessError;
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/seed_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_media.dart'
    show sampleAvatarAsset;
import 'package:apparule/src/core/sample/sample_posts.dart'
    show sampleReelCommentsFor, sampleReels;
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:flutter/services.dart';

/// Seed-backed fake (mobile-implementation.md §6): parses the web mock
/// seed narrative (assets/seed/dev/{me,designers,posts}.json — same ids,
/// counts and photography as `web/src/mocks/seed.ts`) and applies the web
/// store's SEMANTICS over it: viewer-scoped like/save projection, count
/// mutation on toggle, comment count == comment list, follow-graph-derived
/// feed, and explore's near-me tier re-rank. State lives
/// for the provider's keepAlive lifetime; with a `persistence` seam bound
/// (di.dart binds the real service) the viewer's like/save sets and
/// follow list also survive a restart — a like on C2 is still liked on
/// C4, on the next feed refresh, AND on tomorrow's launch (CLASS 1,
/// D01's restart half).
class PostRepositoryFake with FailNextSeam implements PostRepository {
  PostRepositoryFake({
    AssetBundle? bundle,
    DateTime Function()? now,
    this._persistence,
    this.uploadDelay = const Duration(milliseconds: 900),
  })
    // Instance-scoped bundle, never the global rootBundle — its string
    // cache pins futures to the zone that first loaded them, which
    // deadlocks later widget tests (C6 wave finding).
    : _bundle = bundle ?? PlatformAssetBundle(),
       _now = now ?? DateTime.now;

  static const String _meAsset = 'assets/seed/dev/me.json';
  static const String _designersAsset = 'assets/seed/dev/designers.json';
  static const String _postsAsset = 'assets/seed/dev/posts.json';
  static const String _accountsAsset = 'assets/seed/dev/accounts.json';

  final AssetBundle _bundle;
  final DateTime Function() _now;
  final PersistenceService? _persistence;

  /// The C15 publish's simulated upload beat: [createPost] resolves
  /// after this pause, so the composer's per-tile "Uploading…" strips
  /// and loading CTA are a lived state on the dev flavor
  /// (`EarningsRepositoryFake.resolveDelay` precedent — zero in tests
  /// that drive real async).
  final Duration uploadDelay;

  /// The upload gate's TEST_MODE stand-in (docs/flows/upload-gate.md): a
  /// media url mapped to a refusal is refused by [createPost] after the
  /// upload beat, like the gateway's 422 — every refusal walks without a
  /// model. A refusal with an appeal token can be sent through
  /// [askForReview]; the tokens sent so far are in [reviewRequests].
  final Map<String, MediaRefusal> gateRefusals = <String, MediaRefusal>{};
  final Set<String> _reviewRequests = <String>{};
  Set<String> get reviewRequests => Set<String>.unmodifiable(_reviewRequests);

  /// The one in-flight load — concurrent first callers (two providers
  /// watching one keepAlive fake) must all await the SAME parse instead
  /// of the second reading half-loaded state; once loaded, callers get
  /// a fresh completed future built in THEIR zone, so a fake
  /// pre-arranged inside `tester.runAsync` never hands the FakeAsync
  /// test zone a future pinned to another zone (both are profile-wave
  /// findings — the same trap as the C6 rootBundle string cache).
  bool _loaded = false;
  Future<void>? _loading;
  final List<Post> _posts = <Post>[];
  final List<PostComment> _comments = <PostComment>[];

  /// The sample world's Reels: posts on the API, so their comments read,
  /// post and like through this repository too.
  final Set<String> _reelIds = <String>{};
  final List<DesignerSummary> _designers = <DesignerSummary>[];
  final Set<String> _likedPostIds = <String>{};
  final Set<String> _savedPostIds = <String>{};
  final Set<String> _repostedPostIds = <String>{};
  final Set<String> _likedCommentIds = <String>{};
  final Set<String> _follows = <String>{};
  ({String city, String state, String country})? _viewerLocation;
  final Map<String, ({String city, String state, String country})>
  _designerLocations =
      <String, ({String city, String state, String country})>{};
  final Map<String, String> _designerBios = <String, String>{};

  /// Display-case bios (the search map above lowercases; C9 headers
  /// render the seed's original casing).
  final Map<String, String> _designerDisplayBios = <String, String>{};

  /// A regular account's header text (bio and city), by username: me and
  /// the accounts.json community cast.
  final Map<String, ({String? bio, String? locality})> _regulars =
      <String, ({String? bio, String? locality})>{};

  /// Every known account (me + designers + the accounts.json community
  /// cast) — the C12 rows' display fields.
  final Map<String, ({String displayName, String? avatarUrl})> _accounts =
      <String, ({String displayName, String? avatarUrl})>{};

  /// The full follow graph as `follower→designer` edges, seed order
  /// (accounts.json `follows` — web seedFollows verbatim). The viewer's
  /// edges stay mirrored into [_follows] so every existing derivation
  /// (feed, explore morphs) reads the same state C12 mutates.
  final List<(String, String)> _graphEdges = <(String, String)>[];

  String _viewerUsername = 'temi.adeyemi';
  String _viewerId = 'acc-temi';
  int _commentSequence = 0;
  final Map<String, PostComment> _commentsByKey = <String, PostComment>{};
  int _postSequence = 0;

  Future<void> _ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= () async {
      await _load();
      _loaded = true;
    }();
  }

  Future<void> _load() async {
    final now = _now();

    if (await loadSeedJson(_bundle, _meAsset) case final me?) {
      _viewerUsername = me['username'] as String? ?? _viewerUsername;
      _viewerId = me['id'] as String? ?? _viewerId;
      _accounts[_viewerUsername] = (
        displayName: me['display_name'] as String? ?? _viewerUsername,
        avatarUrl: me['avatar_url'] as String?,
      );
      _follows.addAll((me['follows'] as List<dynamic>).cast<String>());
      _likedPostIds.addAll(
        (me['liked_post_ids'] as List<dynamic>).cast<String>(),
      );
      _savedPostIds.addAll(
        (me['saved_post_ids'] as List<dynamic>).cast<String>(),
      );
      if (me['profile_location'] case final Map<String, dynamic> location) {
        _viewerLocation = _locationOf(location);
      }
      _regulars[_viewerUsername] = (
        bio: me['bio'] as String?,
        locality: _viewerLocation?.city,
      );
    }

    if (await loadSeedJson(_bundle, _designersAsset) case final seed?) {
      for (final entry in seed['designers'] as List<dynamic>) {
        final json = entry as Map<String, dynamic>;
        final location = _locationOf(json['location'] as Map<String, dynamic>);
        final username = json['username'] as String;
        _designerLocations[username] = location;
        final bio = json['bio'] as String? ?? '';
        _designerBios[username] = bio.toLowerCase();
        _designerDisplayBios[username] = bio;
        _accounts[username] = (
          displayName: json['display_name'] as String,
          avatarUrl: json['avatar_url'] as String?,
        );
        _designers.add(
          DesignerSummary(
            username: username,
            displayName: json['display_name'] as String,
            locality: location.city,
            avatarUrl: json['avatar_url'] as String?,
            verified: json['verified'] as bool? ?? false,
          ),
        );
      }
    }

    if (await loadSeedJson(_bundle, _accountsAsset) case final seed?) {
      for (final entry in seed['accounts'] as List<dynamic>) {
        final json = entry as Map<String, dynamic>;
        final username = json['username'] as String;
        _accounts[username] = (
          displayName: json['display_name'] as String,
          avatarUrl: json['avatar_url'] as String?,
        );
        _regulars[username] = (
          bio: json['bio'] as String?,
          locality:
              (json['location'] as Map<String, dynamic>?)?['city'] as String?,
        );
      }
      for (final entry in seed['follows'] as List<dynamic>) {
        final edge = (entry as List<dynamic>).cast<String>();
        _graphEdges.add((edge[0], edge[1]));
        // The seed lists the viewer's own edges too — union keeps the
        // graph and the viewer set telling one story.
        if (edge[0] == _viewerUsername) _follows.add(edge[1]);
      }
    }

    if (await loadSeedJson(_bundle, _postsAsset) case final seed?) {
      for (final entry in seed['posts'] as List<dynamic>) {
        _posts.add(_postFromSeed(entry as Map<String, dynamic>, now));
      }
      for (final entry in seed['comments'] as List<dynamic>) {
        _comments.add(_commentFromSeed(entry as Map<String, dynamic>, now));
      }
    }

    for (final reel in sampleReels) {
      _reelIds.add(reel.id);
      for (final comment in sampleReelCommentsFor(reel.id)) {
        _comments.add(
          PostComment(
            id: comment.id,
            postId: reel.id,
            author: CommentAuthor(
              id: 'acc-${comment.author}',
              username: comment.author,
              avatarUrl: sampleAvatarAsset(comment.author),
            ),
            body: comment.text,
            createdAt: comment.createdAt,
            likeCount: comment.likes,
            parentId: comment.parentId,
          ),
        );
      }
    }

    await _applyPersistedEngagement();
  }

  /// The persisted engagement overlay REPLACES the seed sets it covers —
  /// an unlike of a seed-liked post must stay unliked after a restart, so
  /// a written set is the whole truth, not a union. Best-effort: the
  /// overlay is a convenience layer over the seed — a storage failure
  /// (no plugin in a bare test scope) degrades to seed defaults, never
  /// to a broken feed.
  Future<void> _applyPersistedEngagement() async {
    final persistence = _persistence;
    if (persistence == null) return;
    final ({List<String>? liked, List<String>? saved, List<String>? follows})
    overlay;
    try {
      overlay = await persistence.readFakeEngagement();
    } on Object {
      return;
    }
    if (overlay.liked case final liked?) {
      _likedPostIds
        ..clear()
        ..addAll(liked);
    }
    if (overlay.saved case final saved?) {
      _savedPostIds
        ..clear()
        ..addAll(saved);
    }
    if (overlay.follows case final follows?) {
      _follows
        ..clear()
        ..addAll(follows);
      // Re-derive the viewer's graph edges so C12 lists, profile counts
      // and the feed all read the restored truth.
      _graphEdges.removeWhere((edge) => edge.$1 == _viewerUsername);
      for (final username in follows) {
        _graphEdges.add((_viewerUsername, username));
      }
    }
  }

  /// Best-effort write-through — same degradation contract as
  /// [_applyPersistedEngagement]: a storage failure never fails the
  /// mutation it rides on.
  Future<void> _persist(
    Future<void> Function(PersistenceService persistence) write,
  ) async {
    final persistence = _persistence;
    if (persistence == null) return;
    try {
      await write(persistence);
    } on Object {
      // Seed-overlay convenience only — the in-memory truth already
      // mutated.
    }
  }

  static ({String city, String state, String country}) _locationOf(
    Map<String, dynamic> json,
  ) => (
    city: json['city'] as String,
    state: json['state'] as String,
    country: json['country'] as String,
  );

  Post _postFromSeed(Map<String, dynamic> json, DateTime now) {
    final designer = json['designer'] as Map<String, dynamic>;
    return Post(
      id: json['id'] as String,
      designer: PostDesigner(
        id: designer['id'] as String,
        username: designer['username'] as String,
        displayName: designer['display_name'] as String,
        avatarUrl: designer['avatar_url'] as String?,
        verified: designer['verified'] as bool? ?? false,
        locality: _designers
            .where((entry) => entry.username == designer['username'])
            .firstOrNull
            ?.locality,
      ),
      caption: json['caption'] as String,
      styleTags: (json['style_tags'] as List<dynamic>).cast<String>(),
      media: <PostMedia>[
        for (final media in json['media'] as List<dynamic>)
          PostMedia(
            url: (media as Map<String, dynamic>)['url'] as String,
            altText: media['alt_text'] as String,
          ),
      ],
      likeCount: (json['like_count'] as num).toInt(),
      commentCount: (json['comment_count'] as num).toInt(),
      repostCount: (json['like_count'] as num).toInt() ~/ 4,
      saveCount: (json['like_count'] as num).toInt() ~/ 2,
      shareCount: (json['like_count'] as num).toInt() * 3 ~/ 4,
      basePriceCents: (json['base_price_cents'] as num?)?.toInt(),
      currency: json['currency'] as String? ?? '',
      turnaroundDays: (json['turnaround_days'] as num?)?.toInt() ?? 0,
      createdAt: seedDaysAgo(now, json['created_days_ago'] as num),
    );
  }

  PostComment _commentFromSeed(Map<String, dynamic> json, DateTime now) {
    final author = json['author'] as Map<String, dynamic>;
    return PostComment(
      id: json['id'] as String,
      postId: json['post_id'] as String,
      author: CommentAuthor(
        id: author['id'] as String,
        username: author['username'] as String,
        avatarUrl: author['avatar_url'] as String?,
      ),
      body: json['body'] as String,
      likeCount: (json['like_count'] as num?)?.toInt() ?? 0,
      createdAt: seedDaysAgo(now, json['created_days_ago'] as num),
    );
  }

  /// Viewer-scoped projection (web store `viewPost` parity).
  Post _view(Post post) => post.copyWith(
    liked: _likedPostIds.contains(post.id),
    saved: _savedPostIds.contains(post.id),
    reposted: _repostedPostIds.contains(post.id),
  );

  Post _postById(String id) => _posts.firstWhere(
    (post) => post.id == id,
    orElse: () {
      throw NotFoundError('Post not found: $id');
    },
  );

  @override
  Future<List<Post>> homeFeed() async {
    await _ensureLoaded();
    // Followed designers PLUS the viewer's own posts: the C15 publish
    // lands at the top of the author's feed (web B5 "publish → the post
    // lands at the top of the feed"; the two-surface contract test pins
    // it). Seed posts are all designer-authored, so the union is
    // invisible until the viewer publishes.
    return <Post>[
      for (final post in _posts)
        if (_follows.contains(post.designer.username) ||
            post.designer.username == _viewerUsername)
          _view(post),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// The server's `category` rules (R120): women and men match the audience
  /// tag, unisex matches both; a post with no audience tag falls back to the
  /// older tags a poster typed.
  static bool _inCategory(Post post, String category) {
    final tags = post.styleTags.map((tag) => tag.toLowerCase()).toSet();
    bool any(Set<String> words) => tags.any(words.contains);
    switch (category) {
      case 'women' || 'men':
        if (tags.contains(category) || tags.contains('unisex')) return true;
        if (any(const <String>{'women', 'men'})) return false;
        return any(category == 'women' ? _womenTags : _menTags);
      case 'ankara':
        return tags.contains('ankara');
      case 'aso_oke':
        return any(const <String>{'aso-oke', 'asooke'});
      case 'lagos':
        return any(const <String>{'lagos', 'lagosbride'});
      default:
        throw ArgumentError.value(category, 'category');
    }
  }

  static const Set<String> _womenTags = <String>{
    'bridal',
    'bridesmaids',
    'weddingdress',
    'eveningwear',
    'evening',
    'ballgown',
    'mermaid',
    'asoebi',
    'silkslip',
    'redgown',
    'dress',
  };

  static const Set<String> _menTags = <String>{
    'menswear',
    'groom',
    'groomsmen',
    'weddingmenswear',
  };

  @override
  Future<PagedPage<Post>> explorePage({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
    String? cursor,
  }) async {
    await _ensureLoaded();
    var posts = _posts.toList();
    if (category != null) {
      posts = posts.where((post) => _inCategory(post, category)).toList();
    }
    final needle = query.trim().toLowerCase();
    if (needle.isNotEmpty) {
      posts = posts
          .where(
            (post) =>
                post.caption.toLowerCase().contains(needle) ||
                post.designer.username.contains(needle) ||
                post.designer.displayName.toLowerCase().contains(needle) ||
                post.styleTags.any((t) => t.contains(needle)),
          )
          .toList();
    }
    if (tag != null) {
      posts = posts.where((post) => post.styleTags.contains(tag)).toList();
    }
    posts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (nearMe && _viewerLocation != null) {
      // Proximity RANKING, not a hard gate: locationless designers simply
      // sort last; recency holds within a tier (stable mergeSort-free
      // approach: decorate + stable comparison on tier only).
      final home = _viewerLocation!;
      int tierOf(Post post) {
        final location = _designerLocations[post.designer.username];
        if (location == null || location.country != home.country) return 3;
        if (location.city == home.city && location.state == home.state) {
          return 0;
        }
        if (location.state == home.state) return 1;
        return 2;
      }

      final decorated =
          <(int, int, Post)>[
            for (final (index, post) in posts.indexed)
              (tierOf(post), index, post),
          ]..sort((a, b) {
            final byTier = a.$1.compareTo(b.$1);
            return byTier != 0 ? byTier : a.$2.compareTo(b.$2);
          });
      posts = <Post>[for (final entry in decorated) entry.$3];
    }
    return pageOfList(posts.map(_view).toList(), cursor);
  }

  @override
  Future<PagedPage<DesignerSummary>> designersPage(
    String query, {
    String? cursor,
  }) async {
    await _ensureLoaded();
    final needle = query.trim().toLowerCase();
    return pageOfList(
      needle.isEmpty
          ? const <DesignerSummary>[]
          : <DesignerSummary>[
              for (final designer in _designers)
                if (designer.username.contains(needle) ||
                    designer.displayName.toLowerCase().contains(needle) ||
                    (_designerBios[designer.username] ?? '').contains(needle))
                  designer.copyWith(
                    viewerFollows: _follows.contains(designer.username),
                  ),
            ],
      cursor,
    );
  }

  @override
  Future<List<DesignerSummary>> suggestedDesigners() async {
    await _ensureLoaded();
    return <DesignerSummary>[
      for (final designer in _designers)
        if (designer.username != _viewerUsername &&
            !_follows.contains(designer.username))
          designer.copyWith(viewerFollows: false),
    ];
  }

  @override
  Future<Post> post(String id) async {
    await _ensureLoaded();
    return _view(_postById(id));
  }

  @override
  Future<Post> setLiked(String id, {required bool on}) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    // Idempotent set semantics: the count moves only when the set does.
    final changed = on ? _likedPostIds.add(id) : _likedPostIds.remove(id);
    final updated = changed
        ? post.copyWith(likeCount: max(0, post.likeCount + (on ? 1 : -1)))
        : post;
    _posts[_posts.indexOf(post)] = updated;
    await _persist((p) => p.writeFakeLikedPostIds(_likedPostIds.toList()));
    return _view(updated);
  }

  @override
  Future<Post> setSaved(String id, {required bool on}) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    final changed = on ? _savedPostIds.add(id) : _savedPostIds.remove(id);
    final updated = changed
        ? post.copyWith(saveCount: max(0, post.saveCount + (on ? 1 : -1)))
        : post;
    _posts[_posts.indexOf(post)] = updated;
    await _persist((p) => p.writeFakeSavedPostIds(_savedPostIds.toList()));
    return _view(updated);
  }

  /// The posts the viewer marked Not Interested.
  final Set<String> notInterestedPostIds = <String>{};

  @override
  Future<void> setNotInterested(String id, {required bool on}) async {
    await _ensureLoaded();
    maybeFailNext();
    _postById(id);
    if (on) {
      notInterestedPostIds.add(id);
    } else {
      notInterestedPostIds.remove(id);
    }
  }

  @override
  Future<Post> setReposted(String id, {required bool on}) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    final changed = on ? _repostedPostIds.add(id) : _repostedPostIds.remove(id);
    final updated = changed
        ? post.copyWith(repostCount: max(0, post.repostCount + (on ? 1 : -1)))
        : post;
    _posts[_posts.indexOf(post)] = updated;
    return _view(updated);
  }

  @override
  Future<int> countShare(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    final updated = post.copyWith(shareCount: post.shareCount + 1);
    _posts[_posts.indexOf(post)] = updated;
    return updated.shareCount;
  }

  @override
  Future<void> setFollow(String username, {required bool follow}) async {
    await _ensureLoaded();
    maybeFailNext();
    final edge = (_viewerUsername, username);
    if (follow) {
      _follows.add(username);
      if (!_graphEdges.contains(edge)) _graphEdges.add(edge);
    } else {
      _follows.remove(username);
      _graphEdges.remove(edge);
    }
    await _persist((p) => p.writeFakeFollows(_follows.toList()));
  }

  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) async {
    await _ensureLoaded();
    final all = <PostComment>[
      for (final comment in _comments)
        if (comment.postId == postId)
          comment.copyWith(liked: _likedCommentIds.contains(comment.id)),
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return pageOfList(all, cursor);
  }

  @override
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
    String? clientKey,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    final sent = clientKey == null ? null : _commentsByKey[clientKey];
    if (sent != null) return sent;
    final post = _reelIds.contains(postId) ? null : _postById(postId);
    final comment = PostComment(
      id: 'cmt-local-${++_commentSequence}',
      postId: postId,
      // The signed-in §6 test user authors composer comments.
      author: const CommentAuthor(id: 'acc-temi', username: 'temi.adeyemi'),
      body: body,
      createdAt: _now(),
      parentId: parentId,
    );
    _comments.add(comment);
    if (clientKey != null) _commentsByKey[clientKey] = comment;
    // The web store's unit-gated invariant: count mirrors the list.
    if (post != null) {
      _posts[_posts.indexOf(post)] = post.copyWith(
        commentCount: post.commentCount + 1,
      );
    }
    return comment;
  }

  @override
  Future<PostComment> setCommentLiked(
    String commentId, {
    required bool on,
  }) async {
    await _ensureLoaded();
    maybeFailNext();
    final index = _comments.indexWhere((comment) => comment.id == commentId);
    if (index < 0) throw StateError('Comment not found: $commentId');
    final comment = _comments[index];
    final changed = on
        ? _likedCommentIds.add(commentId)
        : _likedCommentIds.remove(commentId);
    final updated = changed
        ? comment.copyWith(likeCount: max(0, comment.likeCount + (on ? 1 : -1)))
        : comment;
    _comments[index] = updated;
    return updated.copyWith(liked: on);
  }

  @override
  Future<void> deleteComment(String commentId) async {
    await _ensureLoaded();
    maybeFailNext();
    final comment = _comments.where((c) => c.id == commentId).firstOrNull;
    if (comment == null) throw StateError('Comment not found: $commentId');
    final gone = <String>{
      for (final c in _comments)
        if (c.id == commentId || c.parentId == commentId) c.id,
    };
    _comments.removeWhere((c) => gone.contains(c.id));
    final post = _posts.where((p) => p.id == comment.postId).firstOrNull;
    if (post != null) {
      _posts[_posts.indexOf(post)] = post.copyWith(
        commentCount: max(0, post.commentCount - gone.length),
      );
    }
  }

  // -- profiles & social lists (C9/C12 — web store parity) ------------------

  /// Designer-status seam (recorded, fix-wave Lane A): this list and
  /// `EarningsRepositoryFake._status` both parse `designers.json`, so
  /// they agree at load — but `enableDesigner` (C13) mutates ONLY the
  /// earnings fake, and a session-enabled designer never joins this
  /// list (no posts yet, so C2/C3/C9-public render identically either
  /// way). Reconciling to one source means a cross-repository
  /// dependency the `*Remote` wave dissolves server-side — not worth
  /// building into the fakes. Compositors (profile_view_model.dart)
  /// already read designer-side truth from the earnings repository.
  bool _isDesigner(String username) =>
      _designers.any((designer) => designer.username == username);

  UserSummary _summaryOf(String username) {
    final account = _accounts[username];
    final designer = _isDesigner(username);
    final verified =
        designer &&
        _designers.firstWhere((entry) => entry.username == username).verified;
    return UserSummary(
      username: username,
      displayName: account?.displayName ?? username,
      avatarUrl: account?.avatarUrl,
      verified: verified,
      isDesigner: designer,
      viewerFollows: designer && _follows.contains(username),
    );
  }

  @override
  Future<PublicProfile> publicProfile(String username) async {
    await _ensureLoaded();
    final account = _accounts[username];
    if (account == null) throw NotFoundError('Profile not found: $username');
    final followers = _graphEdges.where((edge) => edge.$2 == username).length;
    final following = _graphEdges.where((edge) => edge.$1 == username).length;
    if (_isDesigner(username)) {
      final designer = _designers.firstWhere(
        (entry) => entry.username == username,
      );
      return PublicProfile(
        username: username,
        displayName: designer.displayName,
        avatarUrl: designer.avatarUrl,
        bio: _designerDisplayBios[username],
        locality: designer.locality,
        isDesigner: true,
        verified: designer.verified,
        postsCount: _posts
            .where((post) => post.designer.username == username)
            .length,
        followersCount: followers,
        followingCount: following,
        viewerFollows: _follows.contains(username),
        viewerIsSelf: username == _viewerUsername,
      );
    }
    final regular = _regulars[username];
    return PublicProfile(
      username: username,
      displayName: account.displayName,
      avatarUrl: account.avatarUrl,
      bio: regular?.bio,
      locality: regular?.locality,
      followersCount: followers,
      followingCount: following,
      viewerIsSelf: username == _viewerUsername,
    );
  }

  @override
  Future<List<Post>> postsBy(String username) async {
    await _ensureLoaded();
    return <Post>[
      for (final post in _posts)
        if (post.designer.username == username) _view(post),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<PagedPage<Post>> postsPage(String username, {String? cursor}) async =>
      pageOfList(await postsBy(username), cursor);

  @override
  Future<PagedPage<Post>> savedPostsPage({String? cursor}) async {
    await _ensureLoaded();
    return pageOfList(
      <Post>[
        for (final post in _posts)
          if (_savedPostIds.contains(post.id)) _view(post),
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      cursor,
    );
  }

  @override
  Future<PagedPage<Post>> repostsPage(String username, {String? cursor}) async {
    await _ensureLoaded();
    return const PagedPage<Post>(<Post>[]);
  }

  @override
  Future<PagedPage<Post>> taggedPage(String username, {String? cursor}) async {
    await _ensureLoaded();
    return const PagedPage<Post>(<Post>[]);
  }

  @override
  Future<List<UserSummary>> followersOf(String username) async {
    await _ensureLoaded();
    return <UserSummary>[
      for (final edge in _graphEdges)
        if (edge.$2 == username) _summaryOf(edge.$1),
    ];
  }

  @override
  Future<List<UserSummary>> followingOf(String username) async {
    await _ensureLoaded();
    return <UserSummary>[
      for (final edge in _graphEdges)
        if (edge.$1 == username) _summaryOf(edge.$2),
    ];
  }

  @override
  Future<PagedPage<UserSummary>> followersPage(
    String username, {
    String? cursor,
  }) async => pageOfList(await followersOf(username), cursor);

  @override
  Future<PagedPage<UserSummary>> followingPage(
    String username, {
    String? cursor,
  }) async => pageOfList(await followingOf(username), cursor);

  // -- C15 composer (web store `createPost` parity) --------------------------

  /// The garment length the last [createPost] was given, for tests.
  double? publishedGarmentLengthCm;

  /// What the next [uploadEarly] calls do, in order: an error to throw, or
  /// a [Future] to wait on before answering. Once spent, the photos are up
  /// at once.
  final List<Object> earlyUploads = <Object>[];

  /// How many times the composer sent its photos up early.
  int earlyUploadCalls = 0;

  @override
  Future<void> uploadEarly(
    List<PostMedia> media, {
    void Function()? onSafetyCheckStarting,
  }) async {
    earlyUploadCalls++;
    if (earlyUploads.isEmpty) return;
    final next = earlyUploads.removeAt(0);
    if (next is Future<void>) return next;
    // The armed value is an Exception or Error, as the test chose.
    // ignore: only_throw_errors
    throw next;
  }

  /// The words in the caption and the picture names that the vocabulary
  /// holds, and the audience they point at: the TEST_MODE stand-in for the
  /// model, deterministic so a walk is repeatable. Words for both audiences
  /// make Unisex, none at all make no audience.
  @override
  Future<TagSuggestion> suggestTags({
    required List<PostMedia> media,
    required String caption,
  }) async {
    const vocabulary = TagVocabulary.standard;
    final text = <String>[
      caption,
      for (final item in media) item.url.split('/').last.split('.').first,
    ].join(' ').toLowerCase().split(RegExp('[^a-z]+')).join(' ');
    bool has(String word) {
      final parts = word.split('-');
      return RegExp(
        '\\b(${parts.join(' ')}|${parts.join()})(s|es)?\\b',
      ).hasMatch(text);
    }

    final tags = <String>[
      for (final word in vocabulary.all)
        if (has(word)) word,
    ].take(6).toList();
    final men = <String>['agbada', 'suit', 'groom', 'men', 'menswear'].any(has);
    final women = <String>[
      'dress',
      'gown',
      'skirt',
      'blouse',
      'bridal',
      'bride',
      'women',
    ].any(has);
    return TagSuggestion(
      audience: men && women
          ? PostAudience.unisex
          : men
          ? PostAudience.men
          : women
          ? PostAudience.women
          : null,
      tags: tags,
    );
  }

  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags = const <String>[],
    double? garmentLengthCm,
  }) async {
    publishedGarmentLengthCm = garmentLengthCm;
    await _ensureLoaded();
    maybeFailNext();
    // Web-store `validation_failed` parity — the composer gates the CTA
    // on ≥1 photo, but the repository re-asserts its own invariant.
    if (media.isEmpty || media.length > 10) {
      throw StateError('Posts carry 1-10 images');
    }
    // The simulated upload beat (dev flavor sees the uploading state);
    // rides the fake timer in widget tests, zero in async unit tests.
    if (uploadDelay > Duration.zero) {
      await Future<void>.delayed(uploadDelay);
    }
    // The gate asks before anything is published, first refused photo
    // wins (the gateway's `details.index`).
    for (final (index, item) in media.indexed) {
      final refusal = gateRefusals[item.url];
      if (refusal != null) {
        throw MediaRefusedException(index: index, refusal: refusal);
      }
    }
    // The signed-in viewer authors composer posts. Designer gating lives
    // at the chooser (M-11) — this fake cannot see the earnings side's
    // session-enabled designer flag (the recorded designer-status seam
    // above), so it never re-gates, unlike the web store's
    // `designer_profile_required`.
    final account = _accounts[_viewerUsername];
    final post = Post(
      id: 'post-local-${++_postSequence}',
      designer: PostDesigner(
        id: _viewerId,
        username: _viewerUsername,
        displayName: account?.displayName ?? _viewerUsername,
        avatarUrl: account?.avatarUrl,
      ),
      caption: caption,
      styleTags: styleTags,
      media: media,
      likeCount: 0,
      commentCount: 0,
      createdAt: _now(),
      // The composer sets no price, so the post names no currency.
      currency: '',
      snapshotSessionId: snapshotSessionId,
    );
    _posts.insert(0, post);
    return _view(post);
  }

  @override
  Future<Post> setGarmentLength(String id, double cm) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    if (post.designer.username != _viewerUsername) {
      throw NoAccessError('Only the author can edit');
    }
    final updated = post.copyWith(
      garmentLengthCm: cm,
      garmentLengthWanted: false,
    );
    _posts[_posts.indexOf(post)] = updated;
    return updated;
  }

  @override
  Future<void> deletePost(String id) async {
    await _ensureLoaded();
    maybeFailNext();
    final post = _postById(id);
    // The API's rule (web store `deletePost` parity): only the author deletes.
    if (post.designer.username != _viewerUsername) {
      throw NoAccessError('Only the author can delete');
    }
    _posts.remove(post);
    _comments.removeWhere((comment) => comment.postId == id);
    _likedPostIds.remove(id);
    _savedPostIds.remove(id);
    _repostedPostIds.remove(id);
  }

  @override
  Future<void> askForReview(String appealToken) async {
    maybeFailNext();
    final known = gateRefusals.values.any(
      (refusal) => refusal.appealToken == appealToken,
    );
    if (!known) {
      throw StateError('No upload is waiting on that appeal token');
    }
    _reviewRequests.add(appealToken);
  }
}
