import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/feed/domain/story_rail_entry.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:dio/dio.dart';

/// The real post, feed and comment calls over `/api/v1` (api.md §5): feed,
/// explore, post, like, save, follow, comments, report, saved and a
/// designer's posts. The API has no endpoint yet for stories, comment
/// likes, comment replies, the liked list,
/// publishing (the media-ticket upload needs the picked bytes) or the
/// review appeal; those answer from [_fallback] until the backend adds them.
/// A profile header is the real `GET /profiles/{username}`: a designer's
/// bio, city and counts, a regular account's bio, city and following count.
class PostRepositoryApi implements PostRepository {
  PostRepositoryApi({required this._dio, required this._fallback});

  static const int _pageLimit = 100;
  static const int _maxPages = 5;

  final Dio _dio;
  final PostRepository _fallback;

  /// Every item of a cursor-paged list, following `next_cursor` up to
  /// [_maxPages] pages.
  Future<List<Map<String, dynamic>>> _items(
    String path, {
    Map<String, Object?> query = const <String, Object?>{},
  }) async {
    final items = <Map<String, dynamic>>[];
    String? cursor;
    for (var page = 0; page < _maxPages; page++) {
      final response = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: <String, Object?>{
          ...query,
          'limit': _pageLimit,
          'cursor': ?cursor,
        },
      );
      final data = response.data ?? const <String, dynamic>{};
      items.addAll(
        (data['items'] as List<dynamic>? ?? const <dynamic>[])
            .cast<Map<String, dynamic>>(),
      );
      cursor = data['next_cursor'] as String?;
      if (cursor == null) break;
    }
    return items;
  }

  @override
  Future<List<Post>> homeFeed() async => <Post>[
    for (final json in await _items('/api/v1/feed')) _post(json),
  ];

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    bool nearMe = false,
  }) async {
    final needle = query.trim();
    final posts = await _items(
      '/api/v1/explore',
      query: <String, Object?>{
        if (needle.isNotEmpty) 'q': needle,
        'tags': ?tag,
        if (nearMe) 'near_me': '1',
      },
    );
    final designers = needle.isEmpty
        ? const <Map<String, dynamic>>[]
        : await _items(
            '/api/v1/designers',
            query: <String, Object?>{'q': needle},
          );
    return ExploreResults(
      posts: <Post>[for (final json in posts) _post(json)],
      designers: <DesignerSummary>[
        for (final json in designers)
          DesignerSummary(
            username: json['username'] as String,
            displayName: json['display_name'] as String,
            locality: json['meta'] as String? ?? '',
            avatarUrl: json['avatar_url'] as String?,
            verified: json['verified'] as bool? ?? false,
            viewerFollows: json['viewer_follows'] as bool? ?? false,
          ),
      ],
    );
  }

  @override
  Future<Post> post(String id) async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/posts/$id');
    return _post(response.data!);
  }

  @override
  Future<Post> toggleLike(String id) async {
    final current = await post(id);
    await _setEngagement(id, 'like', on: !current.liked);
    return post(id);
  }

  @override
  Future<Post> toggleSave(String id) async {
    final current = await post(id);
    await _setEngagement(id, 'save', on: !current.saved);
    return post(id);
  }

  @override
  Future<Post> toggleRepost(String id) async {
    final current = await post(id);
    await _setEngagement(id, 'repost', on: !current.reposted);
    return post(id);
  }

  @override
  Future<int> countShare(String id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/posts/$id/share',
    );
    return response.data!['share_count'] as int? ?? 0;
  }

  Future<void> _setEngagement(
    String id,
    String kind, {
    required bool on,
  }) async {
    final path = '/api/v1/posts/$id/$kind';
    if (on) {
      await _dio.post<void>(path);
    } else {
      await _dio.delete<void>(path);
    }
  }

  @override
  Future<void> setFollow(String username, {required bool follow}) async {
    final path = '/api/v1/follows/$username';
    if (follow) {
      await _dio.post<void>(path);
    } else {
      await _dio.delete<void>(path);
    }
  }

  /// The viewer's heart on each comment read so far, so a toggle knows
  /// which way to go.
  final Map<String, bool> _commentLiked = <String, bool>{};

  PostComment _remember(PostComment comment) {
    _commentLiked[comment.id] = comment.liked;
    return comment;
  }

  @override
  Future<List<PostComment>> comments(String postId) async => <PostComment>[
    for (final json in await _items('/api/v1/posts/$postId/comments'))
      if (json['hidden_by_moderation'] != true) _remember(_comment(json)),
  ];

  @override
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/posts/$postId/comments',
      data: <String, Object?>{'body': body, 'parent_id': ?parentId},
    );
    return _remember(_comment(response.data!));
  }

  @override
  Future<PostComment> toggleCommentLike(String commentId) async {
    final path = '/api/v1/comments/$commentId/like';
    final on = !(_commentLiked[commentId] ?? false);
    final response = on
        ? await _dio.post<Map<String, dynamic>>(path)
        : await _dio.delete<Map<String, dynamic>>(path);
    return _remember(_comment(response.data!));
  }

  @override
  Future<void> reportPost(
    String postId,
    ReportReason reason, {
    String? detail,
  }) async {
    await _dio.post<void>(
      '/api/v1/reports',
      data: <String, Object?>{
        'subject_kind': 'post',
        'subject_id': postId,
        'reason': reason.name,
        'detail': ?detail,
      },
    );
  }

  @override
  Future<List<Post>> savedPosts() async => <Post>[
    for (final json in await _items('/api/v1/me/saved')) _post(json),
  ];

  @override
  Future<List<Post>> postsBy(String username) async => <Post>[
    for (final json in await _items('/api/v1/profiles/$username/posts'))
      _post(json),
  ];

  @override
  Future<List<Post>> repostsOf(String username) async => <Post>[
    for (final json in await _items('/api/v1/profiles/$username/reposts'))
      if (json['kind'] != 'reel') _post(json),
  ];

  // No endpoint: nothing tags an account yet.
  @override
  Future<List<Post>> taggedIn(String username) async => const <Post>[];

  @override
  Future<List<UserSummary>> followersOf(String username) async => <UserSummary>[
    for (final json in await _items('/api/v1/profiles/$username/followers'))
      _user(json),
  ];

  @override
  Future<List<UserSummary>> followingOf(String username) async => <UserSummary>[
    for (final json in await _items('/api/v1/profiles/$username/following'))
      _user(json),
  ];

  @override
  Future<PublicProfile> publicProfile(String username) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/profiles/$username',
    );
    final json = response.data!;
    final self = json['viewer_is_self'] as bool? ?? false;
    if (json['kind'] == 'designer') {
      final designer = json['designer'] as Map<String, dynamic>;
      return PublicProfile(
        username: designer['username'] as String,
        displayName: designer['display_name'] as String,
        avatarUrl: designer['avatar_url'] as String?,
        bio: _bioOf(designer['bio']),
        locality: _cityOf(designer['location']),
        isDesigner: true,
        verified: designer['verified'] as bool? ?? false,
        postsCount: designer['posts_count'] as int? ?? 0,
        followersCount: designer['followers_count'] as int? ?? 0,
        followingCount: designer['following_count'] as int? ?? 0,
        viewerFollows: json['viewer_follows'] as bool? ?? false,
        viewerIsSelf: self,
      );
    }
    final account = json['account'] as Map<String, dynamic>;
    return PublicProfile(
      username: account['username'] as String,
      displayName: account['display_name'] as String,
      avatarUrl: account['avatar_url'] as String?,
      bio: _bioOf(account['bio']),
      locality: _cityOf(account['location']),
      postsCount: account['posts_count'] as int? ?? 0,
      followersCount: account['followers_count'] as int? ?? 0,
      followingCount: account['following_count'] as int? ?? 0,
      viewerIsSelf: self,
    );
  }

  static String? _bioOf(Object? bio) =>
      bio is String && bio.trim().isNotEmpty ? bio : null;

  static String? _cityOf(Object? location) =>
      location is Map<String, dynamic> ? location['city'] as String? : null;

  // -- No endpoint yet --------------------------------------------------------

  @override
  Future<List<StoryRailEntry>> storyRail() => _fallback.storyRail();

  @override
  Future<void> markStorySeen(String username) =>
      _fallback.markStorySeen(username);

  @override
  Future<List<Post>> likedPosts() => _fallback.likedPosts();

  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
  }) => _fallback.createPost(
    caption: caption,
    media: media,
    snapshotSessionId: snapshotSessionId,
  );

  @override
  Future<void> askForReview(String appealToken) =>
      _fallback.askForReview(appealToken);

  // -- JSON ------------------------------------------------------------------

  /// A post payload as the domain post.
  static Post postFromJson(Map<String, dynamic> json) => _post(json);

  static Post _post(Map<String, dynamic> json) {
    final designer = json['designer'] as Map<String, dynamic>;
    return Post(
      id: json['id'] as String,
      designer: PostDesigner(
        id: designer['id'] as String,
        username: designer['username'] as String,
        displayName: designer['display_name'] as String,
        avatarUrl: designer['avatar_url'] as String?,
        verified: designer['verified'] as bool? ?? false,
        locality: _cityOf(designer['location']),
      ),
      caption: json['caption'] as String? ?? '',
      styleTags: <String>[
        for (final tag in json['style_tags'] as List<dynamic>? ?? const [])
          tag as String,
      ],
      media: <PostMedia>[
        for (final item in json['media'] as List<dynamic>? ?? const [])
          PostMedia(
            url: (item as Map<String, dynamic>)['url'] as String,
            altText: item['alt_text'] as String? ?? '',
          ),
      ],
      likeCount: json['like_count'] as int? ?? 0,
      commentCount: json['comment_count'] as int? ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
      basePriceCents: json['base_price_cents'] as int?,
      currency: json['currency'] as String? ?? 'NGN',
      turnaroundDays: json['turnaround_days'] as int? ?? 0,
      liked: json['liked'] as bool? ?? false,
      saved: json['saved'] as bool? ?? false,
      repostCount: json['repost_count'] as int? ?? 0,
      shareCount: json['share_count'] as int? ?? 0,
      reposted: json['reposted'] as bool? ?? false,
    );
  }

  static PostComment _comment(Map<String, dynamic> json) {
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
      createdAt: DateTime.parse(json['created_at'] as String),
      likeCount: json['like_count'] as int? ?? 0,
      liked: json['liked'] as bool? ?? false,
      parentId: json['parent_id'] as String?,
    );
  }

  static UserSummary _user(Map<String, dynamic> json) => UserSummary(
    username: json['username'] as String,
    displayName: json['display_name'] as String,
    avatarUrl: json['avatar_url'] as String?,
    verified: json['verified'] as bool? ?? false,
    isDesigner: json['is_designer'] as bool? ?? false,
    viewerFollows: json['viewer_follows'] as bool? ?? false,
  );
}
