import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart'
    show fetchPage, listOf, mapOf;
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/models/data/model_json.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_json.dart'
    show isReelJson;
import 'package:dio/dio.dart';

/// The real post, feed and comment calls over `/api/v1` (api.md §5): feed,
/// explore, post, like, save, follow, comments, report, saved, a designer's
/// posts, the composer publish and the review appeal.
/// A profile header is the real `GET /profiles/{username}`: a designer's
/// bio, city and counts, a regular account's bio, city and following count.
class PostRepositoryApi implements PostRepository {
  PostRepositoryApi({required Dio dio, MediaUploader? uploader})
    : _dio = dio,
      _uploader = uploader ?? MediaUploader(dio);

  static const int _pageLimit = 100;
  static const int _pageSize = 20;
  static const int _maxPages = 5;

  final Dio _dio;
  final MediaUploader _uploader;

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

  /// One page of [path] as posts; a Reel among them (reposts, tagged)
  /// carries [Post.reel], so its tile opens the Reels player.
  Future<PagedPage<Post>> _postsPage(
    String path, {
    Map<String, Object?> query = const <String, Object?>{},
    String? cursor,
  }) async {
    final page = await fetchPage(
      _dio,
      path,
      query: query,
      cursor: cursor,
      limit: _pageSize,
    );
    return PagedPage<Post>(<Post>[
      for (final json in page.items) _post(json),
    ], page.nextCursor);
  }

  @override
  Future<PagedPage<Post>> explorePage({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
    String? cursor,
  }) {
    final needle = query.trim();
    return _postsPage(
      '/api/v1/explore',
      query: <String, Object?>{
        if (needle.isNotEmpty) 'q': needle,
        'tags': ?tag,
        'category': ?category,
        if (nearMe) 'near_me': '1',
      },
      cursor: cursor,
    );
  }

  @override
  Future<PagedPage<DesignerSummary>> designersPage(
    String query, {
    String? cursor,
  }) async {
    final page = await fetchPage(
      _dio,
      '/api/v1/designers',
      query: <String, Object?>{'q': query.trim()},
      cursor: cursor,
      limit: _pageSize,
    );
    return PagedPage<DesignerSummary>(<DesignerSummary>[
      for (final json in page.items) _designer(json),
    ], page.nextCursor);
  }

  @override
  Future<List<DesignerSummary>> suggestedDesigners() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/designers/suggested',
    );
    final items =
        response.data?['items'] as List<dynamic>? ?? const <dynamic>[];
    return <DesignerSummary>[
      for (final json in items.cast<Map<String, dynamic>>()) _designer(json),
    ];
  }

  DesignerSummary _designer(Map<String, dynamic> json) => DesignerSummary(
    username: json['username'] as String,
    displayName: json['display_name'] as String,
    locality: json['meta'] as String? ?? '',
    avatarUrl: json['avatar_url'] as String?,
    verified: json['verified'] as bool? ?? false,
    viewerFollows: json['viewer_follows'] as bool? ?? false,
  );

  @override
  Future<Post> post(String id) async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/posts/$id');
    return _post(response.data!);
  }

  @override
  Future<Post> setLiked(String id, {required bool on}) async {
    await _setEngagement(id, 'like', on: on);
    return post(id);
  }

  @override
  Future<Post> setSaved(String id, {required bool on}) async {
    await _setEngagement(id, 'save', on: on);
    return post(id);
  }

  @override
  Future<Post> setReposted(String id, {required bool on}) async {
    await _setEngagement(id, 'repost', on: on);
    return post(id);
  }

  @override
  Future<void> setNotInterested(String id, {required bool on}) =>
      _setEngagement(id, 'not-interested', on: on);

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

  @override
  Future<PagedPage<PostComment>> commentsPage(
    String postId, {
    String? cursor,
  }) async {
    final page = await fetchPage(
      _dio,
      '/api/v1/posts/$postId/comments',
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<PostComment>(<PostComment>[
      for (final json in page.items)
        if (json['hidden_by_moderation'] != true) _comment(json),
    ], page.nextCursor);
  }

  @override
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
    String? clientKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/posts/$postId/comments',
      data: <String, Object?>{'body': body, 'parent_id': ?parentId},
      options: clientKey == null
          ? null
          : Options(headers: <String, String>{'Idempotency-Key': clientKey}),
    );
    return _comment(response.data!);
  }

  @override
  Future<PostComment> setCommentLiked(
    String commentId, {
    required bool on,
  }) async {
    final path = '/api/v1/comments/$commentId/like';
    final response = on
        ? await _dio.post<Map<String, dynamic>>(path)
        : await _dio.delete<Map<String, dynamic>>(path);
    return _comment(response.data!);
  }

  @override
  Future<void> deleteComment(String commentId) async {
    await _dio.delete<void>('/api/v1/comments/$commentId');
  }

  @override
  Future<PagedPage<Post>> savedPostsPage({String? cursor}) =>
      _postsPage('/api/v1/me/saved', cursor: cursor);

  @override
  Future<List<Post>> postsBy(String username) async => <Post>[
    for (final json in await _items('/api/v1/profiles/$username/posts'))
      _post(json),
  ];

  @override
  Future<PagedPage<Post>> postsPage(String username, {String? cursor}) =>
      _postsPage('/api/v1/profiles/$username/posts', cursor: cursor);

  @override
  Future<PagedPage<Post>> repostsPage(String username, {String? cursor}) =>
      _postsPage('/api/v1/profiles/$username/reposts', cursor: cursor);

  @override
  Future<PagedPage<Post>> taggedPage(String username, {String? cursor}) =>
      _postsPage('/api/v1/profiles/$username/tagged', cursor: cursor);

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
  Future<PagedPage<UserSummary>> followersPage(
    String username, {
    String? cursor,
  }) => _peoplePage('/api/v1/profiles/$username/followers', cursor);

  @override
  Future<PagedPage<UserSummary>> followingPage(
    String username, {
    String? cursor,
  }) => _peoplePage('/api/v1/profiles/$username/following', cursor);

  Future<PagedPage<UserSummary>> _peoplePage(
    String path,
    String? cursor,
  ) async {
    final page = await fetchPage(_dio, path, cursor: cursor, limit: 20);
    return PagedPage<UserSummary>(<UserSummary>[
      for (final json in page.items) _user(json),
    ], page.nextCursor);
  }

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
        pressVerified: designer['press_verified'] as bool? ?? false,
        buyerVerified: designer['buyer_verified'] as bool? ?? false,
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
      pressVerified: account['press_verified'] as bool? ?? false,
      buyerVerified: account['buyer_verified'] as bool? ?? false,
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

  // -- Composer ---------------------------------------------------------------

  /// The photos of one composer draft already on their way up or uploaded,
  /// by the picked urls: the tag suggestion and the publish share one upload.
  final Map<String, Future<List<String>>> _uploads =
      <String, Future<List<String>>>{};

  static String _draftKey(List<PostMedia> media) =>
      media.map((item) => item.url).join('\n');

  void _forget(String key) => unawaited(_uploads.remove(key));

  /// Uploads every photo in one composer batch (the gate judges them on the
  /// way in) and answers the ready media ids in order, once per draft. A
  /// refused photo throws `MediaRefusedException` and keeps nothing.
  Future<List<String>> _uploaded(
    List<PostMedia> media, {
    void Function()? onSafetyCheckStarting,
  }) {
    final key = _draftKey(media);
    return _uploads.putIfAbsent(key, () {
      final upload = _uploader.uploadAll(<UploadSource>[
        for (final item in media) UploadSource(item.url),
      ], onSafetyCheckStarting: onSafetyCheckStarting);
      unawaited(upload.then<void>((_) {}, onError: (_) => _forget(key)));
      return upload;
    });
  }

  @override
  Future<void> uploadEarly(
    List<PostMedia> media, {
    void Function()? onSafetyCheckStarting,
  }) => _uploaded(media, onSafetyCheckStarting: onSafetyCheckStarting);

  /// `POST /posts/tag-suggestions` over the first four pictures.
  @override
  Future<TagSuggestion> suggestTags({
    required List<PostMedia> media,
    required String caption,
  }) async {
    final ids = await _uploaded(media);
    final text = caption.trim();
    final response = await mapApiErrors(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/posts/tag-suggestions',
        data: <String, Object?>{
          'media': <Map<String, Object?>>[
            for (final id in ids.take(4)) <String, Object?>{'media_id': id},
          ],
          if (text.isNotEmpty) 'caption': text,
        },
      ),
    );
    return _suggestion(response.data ?? const <String, dynamic>{});
  }

  static TagSuggestion _suggestion(Map<String, dynamic> json) {
    List<String> words(Object? value) => <String>[
      for (final word in value as List<dynamic>? ?? const <dynamic>[])
        if (word is String) word,
    ];
    final vocabulary = json['vocabulary'];
    final lists = vocabulary is Map<String, dynamic> ? vocabulary : null;
    final garment = words(lists?['garment']);
    final occasion = words(lists?['occasion']);
    final fabric = words(lists?['fabric']);
    return TagSuggestion(
      audience: PostAudience.fromWord(json['audience']),
      tags: words(json['tags']),
      vocabulary: garment.isEmpty && occasion.isEmpty && fabric.isEmpty
          ? TagVocabulary.standard
          : TagVocabulary(garment: garment, occasion: occasion, fabric: fabric),
    );
  }

  /// Uploads every photo in one composer batch (or reuses the suggestion's),
  /// then `POST /posts` with the ready media ids in order. A refused photo
  /// throws `MediaRefusedException` before anything is published.
  /// [snapshotSessionId] goes out as `snapshot_session_id`; the composer
  /// passes one only while the capabilities report says `posts_snapshot`
  /// (D95), which no server says today. [styleTags] go out as `style_tags`.
  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags = const <String>[],
    double? garmentLengthCm,
  }) async {
    if (media.isEmpty || media.length > 10) {
      throw ArgumentError.value(media.length, 'media', 'Posts carry 1-10');
    }
    final ids = await _uploaded(media);
    final Response<Map<String, dynamic>> response;
    try {
      response = await mapApiErrors(
        () => _dio.post<Map<String, dynamic>>(
          '/api/v1/posts',
          data: <String, Object?>{
            'caption': caption,
            'snapshot_session_id': ?snapshotSessionId,
            if (styleTags.isNotEmpty) 'style_tags': styleTags,
            'garment_length_cm': ?garmentLengthCm,
            'media': <Map<String, Object?>>[
              for (final (index, item) in media.indexed)
                <String, Object?>{
                  'media_id': ids[index],
                  'alt_text': item.altText,
                },
            ],
          },
        ),
      );
    } on Object {
      // The ids may have expired by the retry: a new attempt uploads again.
      _forget(_draftKey(media));
      rethrow;
    }
    _forget(_draftKey(media));
    return _post(response.data!);
  }

  @override
  Future<Post> setGarmentLength(String id, double cm) async {
    final response = await mapApiErrors(
      () => _dio.patch<Map<String, dynamic>>(
        '/api/v1/posts/$id',
        data: <String, Object?>{'garment_length_cm': cm},
      ),
    );
    return _post(response.data!);
  }

  @override
  Future<void> deletePost(String id) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/posts/$id'));

  /// `POST /media/appeals`: asking again for the same photo answers 200.
  @override
  Future<void> askForReview(String appealToken) => mapApiErrors(
    () => _dio.post<void>(
      '/api/v1/media/appeals',
      data: <String, Object?>{'appeal_token': appealToken},
    ),
  );

  // -- JSON ------------------------------------------------------------------

  /// A post payload as the domain post.
  static Post postFromJson(Map<String, dynamic> json) => _post(json);

  /// Reads both shapes `GET /posts/{id}` answers: a look (`media`,
  /// `base_price_cents` and `currency`) and a Reel or replay (`playback`,
  /// `price` as money, no media), so a Reel read as a post keeps its poster
  /// and price and carries [Post.reel] to open in the Reels player.
  static Post _post(Map<String, dynamic> json) {
    final designer = json['designer'] as Map<String, dynamic>;
    final price = mapOf(json['price']);
    // A price is read only in the currency the server names; none is assumed.
    final currency =
        json['currency'] as String? ?? price['currency'] as String? ?? '';
    final amount =
        (json['base_price_cents'] as num?)?.toInt() ??
        (price['amount_minor'] as num?)?.toInt();
    final poster = mapOf(json['playback'])['poster_url'] as String?;
    final media = listOf(json['media']);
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
        for (final item in media)
          PostMedia(
            url: item['url'] as String,
            altText: item['alt_text'] as String? ?? '',
            rungs: pictureRungsFromJson(item['variants']),
          ),
        if (media.isEmpty && poster != null && poster.isNotEmpty)
          PostMedia(url: poster, altText: json['caption'] as String? ?? ''),
      ],
      likeCount: json['like_count'] as int? ?? 0,
      commentCount: json['comment_count'] as int? ?? 0,
      createdAt: DateTime.parse(json['created_at'] as String),
      basePriceCents: currency.isEmpty ? null : amount,
      currency: currency,
      turnaroundDays: json['turnaround_days'] as int? ?? 0,
      liked: json['liked'] as bool? ?? false,
      saved: json['saved'] as bool? ?? false,
      repostCount: json['repost_count'] as int? ?? 0,
      saveCount: json['save_count'] as int? ?? 0,
      shareCount: json['share_count'] as int? ?? 0,
      reposted: json['reposted'] as bool? ?? false,
      tryOnReady: json['try_on_ready'] as bool? ?? false,
      garmentLengthCm: (json['garment_length_cm'] as num?)?.toDouble(),
      garmentLengthWanted: json['garment_length_wanted'] as bool? ?? false,
      frontPhotoWanted: json['front_photo_wanted'] as bool? ?? false,
      modelTags: <ModelRef>[
        for (final tag in listOf(json['model_tags'])) modelRefFromJson(tag),
      ],
      reel: isReelJson(json),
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
        pressVerified: author['press_verified'] as bool? ?? false,
        buyerVerified: author['buyer_verified'] as bool? ?? false,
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
