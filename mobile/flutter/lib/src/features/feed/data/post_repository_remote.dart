import 'dart:io';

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

/// Real API implementation of [PostRepository] (mobile-implementation.md §1
/// phase 4; api.md §2.3 Social).
///
/// Fronts:
/// - Feed (`GET /api/v1/feed`)
/// - Explore (`GET /api/v1/explore` & `GET /api/v1/designers?q=`)
/// - Posts & engagement (`GET/POST/DELETE /api/v1/posts/{id}`, `/like`, `/save`)
/// - Comments (`GET/POST /api/v1/posts/{id}/comments`, `/comments/{id}/like`)
/// - Social graph (`POST/DELETE /api/v1/follows/{designer}`)
/// - Public profiles & social sheets (`GET /api/v1/profiles/{username}`,
///   `.../posts`, `.../followers`, `.../following`, `GET /api/v1/me/saved`,
///   `GET /api/v1/me/liked`)
/// - Moderation reports (`POST /api/v1/reports`)
/// - Composer publish with media batches (`POST /api/v1/media/tickets`,
///   `GET /api/v1/media/batches/{id}`, `POST /api/v1/posts`)
class PostRepositoryRemote implements PostRepository {
  PostRepositoryRemote({
    required this.dio,
    DateTime Function()? now,
    this.pollInterval = const Duration(milliseconds: 500),
    this.maxPollAttempts = 30,
  }) : _now = now ?? DateTime.now;

  final Dio dio;
  final DateTime Function() _now;
  final Duration pollInterval;
  final int maxPollAttempts;

  /// MI-8: A story ring is lit while the designer has <48h posts.
  static const Duration storyFreshWindow = Duration(hours: 48);

  final Set<String> _seenStories = <String>{};
  final Set<String> _likedPostIds = <String>{};
  final Set<String> _savedPostIds = <String>{};
  final Set<String> _likedCommentIds = <String>{};

  @override
  Future<List<Post>> homeFeed() async {
    final response = await dio.get<Map<String, dynamic>>('/api/v1/feed');
    final data = response.data;
    if (data == null) return const <Post>[];
    final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
    final posts = items
        .whereType<Map<String, dynamic>>()
        .map(_parsePost)
        .toList();
    for (final post in posts) {
      if (post.liked) _likedPostIds.add(post.id);
      if (post.saved) _savedPostIds.add(post.id);
    }
    return posts;
  }

  @override
  Future<List<StoryRailEntry>> storyRail() async {
    final feed = await homeFeed();
    final now = _now();
    final byUsername = <String, StoryRailEntry>{};
    for (final post in feed) {
      final username = post.designer.username;
      final fresh = now.difference(post.createdAt) < storyFreshWindow;
      final existing = byUsername[username];
      byUsername[username] = StoryRailEntry(
        username: username,
        avatarUrl: post.designer.avatarUrl,
        newestPostId: existing?.newestPostId ?? post.id,
        unseen:
            ((existing?.unseen ?? false) || fresh) &&
            !_seenStories.contains(username),
      );
    }
    return byUsername.values.toList();
  }

  @override
  Future<void> markStorySeen(String username) async {
    _seenStories.add(username);
  }

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    bool nearMe = false,
  }) async {
    final queryParams = <String, dynamic>{};
    final trimmedQuery = query.trim();
    if (trimmedQuery.isNotEmpty) {
      queryParams['q'] = trimmedQuery;
    }
    if (tag != null && tag.isNotEmpty) {
      queryParams['tags'] = tag;
    }
    if (nearMe) {
      queryParams['near_me'] = '1';
    }

    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/explore',
      queryParameters: queryParams,
    );

    final data = response.data ?? const <String, dynamic>{};
    final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
    final posts = items
        .whereType<Map<String, dynamic>>()
        .map(_parsePost)
        .toList();

    var designers = const <DesignerSummary>[];
    if (data['designers'] is List) {
      designers = (data['designers'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(_parseDesignerSummary)
          .toList();
    } else if (trimmedQuery.isNotEmpty) {
      try {
        final dResponse = await dio.get<Map<String, dynamic>>(
          '/api/v1/designers',
          queryParameters: <String, dynamic>{'q': trimmedQuery},
        );
        final dData = dResponse.data;
        if (dData != null) {
          final dItems = dData['items'] as List<dynamic>? ??
              (dData is List ? dData as List<dynamic> : const <dynamic>[]);
          designers = dItems
              .whereType<Map<String, dynamic>>()
              .map(_parseDesignerSummary)
              .toList();
        }
      } on Object {
        // Fall back gracefully if designers endpoint is unavailable.
      }
    }

    return ExploreResults(posts: posts, designers: designers);
  }

  @override
  Future<Post> post(String id) async {
    final response = await dio.get<Map<String, dynamic>>('/api/v1/posts/$id');
    final data = response.data;
    if (data == null) {
      throw StateError('Post not found: $id');
    }
    return _parsePost(data);
  }

  @override
  Future<Post> toggleLike(String id) async {
    final isLiked = _likedPostIds.contains(id);
    final Response<dynamic> response;
    if (isLiked) {
      response = await dio.delete<dynamic>('/api/v1/posts/$id/like');
      _likedPostIds.remove(id);
    } else {
      response = await dio.post<dynamic>('/api/v1/posts/$id/like');
      _likedPostIds.add(id);
    }

    if (response.data is Map<String, dynamic> &&
        (response.data as Map<String, dynamic>)['id'] != null) {
      return _parsePost(response.data as Map<String, dynamic>);
    }

    // Refresh updated post from server to return accurate like count.
    try {
      final updated = await post(id);
      return updated.copyWith(liked: !isLiked);
    } on Object {
      return Post(
        id: id,
        designer: const PostDesigner(
          id: '',
          username: '',
          displayName: '',
        ),
        caption: '',
        styleTags: const <String>[],
        media: const <PostMedia>[],
        likeCount: isLiked ? 0 : 1,
        commentCount: 0,
        createdAt: _now(),
        liked: !isLiked,
      );
    }
  }

  @override
  Future<Post> toggleSave(String id) async {
    final isSaved = _savedPostIds.contains(id);
    final Response<dynamic> response;
    if (isSaved) {
      response = await dio.delete<dynamic>('/api/v1/posts/$id/save');
      _savedPostIds.remove(id);
    } else {
      response = await dio.post<dynamic>('/api/v1/posts/$id/save');
      _savedPostIds.add(id);
    }

    if (response.data is Map<String, dynamic> &&
        (response.data as Map<String, dynamic>)['id'] != null) {
      return _parsePost(response.data as Map<String, dynamic>);
    }

    try {
      final updated = await post(id);
      return updated.copyWith(saved: !isSaved);
    } on Object {
      return Post(
        id: id,
        designer: const PostDesigner(
          id: '',
          username: '',
          displayName: '',
        ),
        caption: '',
        styleTags: const <String>[],
        media: const <PostMedia>[],
        likeCount: 0,
        commentCount: 0,
        createdAt: _now(),
        saved: !isSaved,
      );
    }
  }

  @override
  Future<void> setFollow(String username, {required bool follow}) async {
    if (follow) {
      await dio.post<dynamic>('/api/v1/follows/$username');
    } else {
      await dio.delete<dynamic>('/api/v1/follows/$username');
    }
  }

  @override
  Future<List<PostComment>> comments(String postId) async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/posts/$postId/comments',
    );
    final data = response.data;
    if (data == null) return const <PostComment>[];
    final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
    return items
        .whereType<Map<String, dynamic>>()
        .map(_parseComment)
        .toList();
  }

  @override
  Future<PostComment> addComment(
    String postId,
    String body, {
    String? parentId,
  }) async {
    final payload = <String, dynamic>{
      'body': body,
      if (parentId != null) 'parent_id': parentId,
    };
    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/posts/$postId/comments',
      data: payload,
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Failed to add comment to post $postId');
    }
    return _parseComment(data);
  }

  @override
  Future<PostComment> toggleCommentLike(String commentId) async {
    final isLiked = _likedCommentIds.contains(commentId);
    final Response<dynamic> response;
    if (isLiked) {
      response = await dio.delete<dynamic>('/api/v1/comments/$commentId/like');
      _likedCommentIds.remove(commentId);
    } else {
      response = await dio.post<dynamic>('/api/v1/comments/$commentId/like');
      _likedCommentIds.add(commentId);
    }

    if (response.data is Map<String, dynamic>) {
      return _parseComment(response.data as Map<String, dynamic>);
    }

    return PostComment(
      id: commentId,
      postId: '',
      author: const CommentAuthor(id: '', username: ''),
      body: '',
      createdAt: _now(),
      likeCount: isLiked ? 0 : 1,
      liked: !isLiked,
    );
  }

  @override
  Future<void> reportPost(
    String postId,
    ReportReason reason, {
    String? detail,
  }) async {
    final payload = <String, dynamic>{
      'subject_kind': 'post',
      'subject_id': postId,
      'reason': reason.name,
      if (detail != null && detail.isNotEmpty) 'detail': detail,
    };
    await dio.post<dynamic>('/api/v1/reports', data: payload);
  }

  @override
  Future<PublicProfile> publicProfile(String username) async {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/profiles/$username',
    );
    final data = response.data;
    if (data == null) {
      throw StateError('Profile not found: $username');
    }
    return _parsePublicProfile(username, data);
  }

  @override
  Future<List<Post>> postsBy(String username) async {
    try {
      final response = await dio.get<Map<String, dynamic>>(
        '/api/v1/profiles/$username/posts',
      );
      final data = response.data;
      if (data == null) return const <Post>[];
      final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(_parsePost)
          .toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const <Post>[];
      rethrow;
    }
  }

  @override
  Future<List<Post>> likedPosts() async {
    try {
      final response = await dio.get<Map<String, dynamic>>('/api/v1/me/liked');
      final data = response.data;
      if (data == null) return const <Post>[];
      final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(_parsePost)
          .toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const <Post>[];
      rethrow;
    }
  }

  @override
  Future<List<Post>> savedPosts() async {
    try {
      final response = await dio.get<Map<String, dynamic>>('/api/v1/me/saved');
      final data = response.data;
      if (data == null) return const <Post>[];
      final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(_parsePost)
          .toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const <Post>[];
      rethrow;
    }
  }

  @override
  Future<List<UserSummary>> followersOf(String username) async {
    try {
      final response = await dio.get<Map<String, dynamic>>(
        '/api/v1/profiles/$username/followers',
      );
      final data = response.data;
      if (data == null) return const <UserSummary>[];
      final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(_parseUserSummary)
          .toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const <UserSummary>[];
      rethrow;
    }
  }

  @override
  Future<List<UserSummary>> followingOf(String username) async {
    try {
      final response = await dio.get<Map<String, dynamic>>(
        '/api/v1/profiles/$username/following',
      );
      final data = response.data;
      if (data == null) return const <UserSummary>[];
      final items = data['items'] as List<dynamic>? ?? const <dynamic>[];
      return items
          .whereType<Map<String, dynamic>>()
          .map(_parseUserSummary)
          .toList();
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return const <UserSummary>[];
      rethrow;
    }
  }

  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
  }) async {
    if (media.isEmpty || media.length > 10) {
      throw StateError('Posts carry 1-10 images');
    }

    // Process media items: upload any local device files through media batches.
    final processedMedia = <Map<String, dynamic>>[];
    final localFiles = <({int index, String path, String altText})>[];

    for (var i = 0; i < media.length; i++) {
      final item = media[i];
      if (_isLocalFile(item.url)) {
        localFiles.add((index: i, path: item.url, altText: item.altText));
      } else {
        processedMedia.add(<String, dynamic>{
          'url': item.url,
          'alt_text': item.altText,
        });
      }
    }

    if (localFiles.isNotEmpty) {
      final uploadedItems = await _uploadMediaBatch(
        localFiles.map((f) => f.path).toList(),
      );
      for (var j = 0; j < localFiles.length; j++) {
        final uploaded = uploadedItems[j];
        processedMedia.add(<String, dynamic>{
          if (uploaded.mediaId != null && uploaded.mediaId!.isNotEmpty)
            'media_id': uploaded.mediaId,
          if (uploaded.url != null && uploaded.url!.isNotEmpty)
            'url': uploaded.url,
          'alt_text': localFiles[j].altText,
        });
      }
    }

    final payload = <String, dynamic>{
      'caption': caption,
      'media': processedMedia,
      if (snapshotSessionId != null)
        'snapshot_session_id': snapshotSessionId,
    };

    final response = await dio.post<Map<String, dynamic>>(
      '/api/v1/posts',
      data: payload,
    );

    final data = response.data;
    if (data == null) {
      throw StateError('Failed to create post');
    }
    return _parsePost(data);
  }

  bool _isLocalFile(String url) {
    if (url.startsWith('http://') ||
        url.startsWith('https://') ||
        url.startsWith('/demo/')) {
      return false;
    }
    return File(url).existsSync();
  }

  Future<List<({String? mediaId, String? url})>> _uploadMediaBatch(
    List<String> filePaths,
  ) async {
    // 1. Reserve upload batch ticket.
    final ticketResponse = await dio.post<Map<String, dynamic>>(
      '/api/v1/media/tickets',
      data: <String, dynamic>{'count': filePaths.length},
    );
    final ticketData = ticketResponse.data;
    if (ticketData == null) {
      throw StateError('Failed to get media upload ticket');
    }

    final batchId = ticketData['id'] as String;
    final uploadInfo = ticketData['upload'] as Map<String, dynamic>?;
    final uploadUrl = uploadInfo?['url'] as String? ?? '/uploads';
    final uploadTicket = uploadInfo?['ticket'] as String? ?? '';

    // 2. Upload file(s).
    final formData = FormData();
    for (var i = 0; i < filePaths.length; i++) {
      final file = File(filePaths[i]);
      final fileName = file.uri.pathSegments.isNotEmpty
          ? file.uri.pathSegments.last
          : 'image_$i.jpg';
      formData.files.add(
        MapEntry(
          'images',
          MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: fileName,
          ),
        ),
      );
    }

    await dio.post<dynamic>(
      uploadUrl,
      data: formData,
      options: Options(
        headers: <String, dynamic>{
          if (uploadTicket.isNotEmpty) 'Upload-Ticket': uploadTicket,
        },
      ),
    );

    // 3. Poll batch until ready.
    for (var attempt = 0; attempt < maxPollAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(pollInterval);
      }
      final batchResponse = await dio.get<Map<String, dynamic>>(
        '/api/v1/media/batches/$batchId',
      );
      final batch = batchResponse.data;
      if (batch == null) continue;
      final status = batch['status'] as String?;
      if (status == 'ready') {
        final items = batch['items'] as List<dynamic>? ?? const <dynamic>[];
        return items
            .whereType<Map<String, dynamic>>()
            .map(
              (item) => (
                mediaId: item['id'] as String?,
                url: item['url'] as String?,
              ),
            )
            .toList();
      }
    }

    throw StateError('Media batch upload timed out: $batchId');
  }

  Post _parsePost(Map<String, dynamic> json) {
    final designerJson = json['designer'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    final mediaJson = json['media'] as List<dynamic>? ?? const <dynamic>[];

    final media = mediaJson
        .whereType<Map<String, dynamic>>()
        .map(
          (m) => PostMedia(
            url: (m['url'] as String?) ?? '',
            altText: (m['alt_text'] as String?) ?? '',
          ),
        )
        .toList();

    final tagsJson = json['style_tags'] as List<dynamic>? ?? const <dynamic>[];
    final tags = tagsJson.whereType<String>().toList();

    final createdAtRaw = json['created_at'] as String?;
    final createdAt = createdAtRaw != null
        ? DateTime.tryParse(createdAtRaw) ?? _now()
        : _now();

    final id = (json['id'] as String?) ?? '';
    final isLiked = (json['liked'] as bool?) ?? _likedPostIds.contains(id);
    final isSaved = (json['saved'] as bool?) ?? _savedPostIds.contains(id);

    return Post(
      id: id,
      designer: PostDesigner(
        id: (designerJson['id'] as String?) ?? '',
        username: (designerJson['username'] as String?) ?? '',
        displayName: (designerJson['display_name'] as String?) ?? '',
        avatarUrl: designerJson['avatar_url'] as String?,
        verified: (designerJson['verified'] as bool?) ?? false,
      ),
      caption: (json['caption'] as String?) ?? '',
      styleTags: tags,
      media: media,
      likeCount: (json['like_count'] as num?)?.toInt() ?? 0,
      commentCount: (json['comment_count'] as num?)?.toInt() ?? 0,
      createdAt: createdAt,
      basePriceCents: (json['base_price_cents'] as num?)?.toInt(),
      currency: (json['currency'] as String?) ?? 'NGN',
      turnaroundDays: (json['turnaround_days'] as num?)?.toInt() ?? 0,
      liked: isLiked,
      saved: isSaved,
      snapshotSessionId: json['snapshot_session_id'] as String?,
    );
  }

  PostComment _parseComment(Map<String, dynamic> json) {
    final authorJson = json['author'] as Map<String, dynamic>? ??
        const <String, dynamic>{};
    final createdAtRaw = json['created_at'] as String?;
    final createdAt = createdAtRaw != null
        ? DateTime.tryParse(createdAtRaw) ?? _now()
        : _now();
    final id = (json['id'] as String?) ?? '';
    final liked = (json['liked'] as bool?) ?? _likedCommentIds.contains(id);

    return PostComment(
      id: id,
      postId: (json['post_id'] as String?) ?? '',
      author: CommentAuthor(
        id: (authorJson['id'] as String?) ?? '',
        username: (authorJson['username'] as String?) ?? '',
        avatarUrl: authorJson['avatar_url'] as String?,
      ),
      body: (json['body'] as String?) ?? '',
      createdAt: createdAt,
      likeCount: (json['like_count'] as num?)?.toInt() ?? 0,
      liked: liked,
      parentId: json['parent_id'] as String?,
    );
  }

  DesignerSummary _parseDesignerSummary(Map<String, dynamic> json) =>
      DesignerSummary(
        username: (json['username'] as String?) ?? '',
        displayName: (json['display_name'] as String?) ?? '',
        locality: (json['locality'] as String?) ??
            ((json['location'] is Map)
                ? (json['location'] as Map)['city'] as String? ?? ''
                : ''),
        avatarUrl: json['avatar_url'] as String?,
        verified: (json['verified'] as bool?) ?? false,
        viewerFollows: (json['viewer_follows'] as bool?) ?? false,
      );

  UserSummary _parseUserSummary(Map<String, dynamic> json) => UserSummary(
    username: (json['username'] as String?) ?? '',
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    verified: (json['verified'] as bool?) ?? false,
    isDesigner: (json['is_designer'] as bool?) ?? false,
    viewerFollows: (json['viewer_follows'] as bool?) ?? false,
  );

  PublicProfile _parsePublicProfile(
    String username,
    Map<String, dynamic> json,
  ) {
    if (json['kind'] == 'designer' && json['designer'] is Map) {
      final d = json['designer'] as Map<String, dynamic>;
      return PublicProfile(
        username: (d['username'] as String?) ?? username,
        displayName: (d['display_name'] as String?) ?? username,
        avatarUrl: d['avatar_url'] as String?,
        bio: d['bio'] as String?,
        locality: (d['locality'] as String?) ??
            ((d['location'] is Map)
                ? (d['location'] as Map)['city'] as String?
                : null),
        isDesigner: true,
        verified: (d['verified'] as bool?) ?? false,
        postsCount: (d['posts_count'] as num?)?.toInt() ?? 0,
        followersCount: (d['followers_count'] as num?)?.toInt() ?? 0,
        followingCount: (d['following_count'] as num?)?.toInt() ?? 0,
        viewerFollows: (json['viewer_follows'] as bool?) ?? false,
        viewerIsSelf: (json['viewer_is_self'] as bool?) ?? false,
      );
    }

    if (json['kind'] == 'user' && json['account'] is Map) {
      final a = json['account'] as Map<String, dynamic>;
      return PublicProfile(
        username: (a['username'] as String?) ?? username,
        displayName: (a['display_name'] as String?) ?? username,
        avatarUrl: a['avatar_url'] as String?,
        followersCount: (json['followers_count'] as num?)?.toInt() ?? 0,
        followingCount: (json['following_count'] as num?)?.toInt() ?? 0,
        viewerIsSelf: (json['viewer_is_self'] as bool?) ?? false,
      );
    }

    return PublicProfile(
      username: (json['username'] as String?) ?? username,
      displayName: (json['display_name'] as String?) ?? username,
      avatarUrl: json['avatar_url'] as String?,
      bio: json['bio'] as String?,
      locality: (json['locality'] as String?) ??
          ((json['location'] is Map)
              ? (json['location'] as Map)['city'] as String?
              : null),
      isDesigner: (json['is_designer'] as bool?) ?? false,
      verified: (json['verified'] as bool?) ?? false,
      postsCount: (json['posts_count'] as num?)?.toInt() ?? 0,
      followersCount: (json['followers_count'] as num?)?.toInt() ?? 0,
      followingCount: (json['following_count'] as num?)?.toInt() ?? 0,
      viewerFollows: (json['viewer_follows'] as bool?) ?? false,
      viewerIsSelf: (json['viewer_is_self'] as bool?) ?? false,
    );
  }
}
