import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/stories/data/story_json.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:dio/dio.dart';

/// The real story calls over `/api/v1` (api.md §2.6): the tray, one account's
/// stories, seen marks, the author's viewers, posting through the media upload
/// flow, and deleting.
class StoryRepositoryApi implements StoryRepository {
  StoryRepositoryApi({
    required Dio dio,
    required this._viewer,
    MediaUploader? uploader,
  }) : _dio = dio,
       _uploader = uploader ?? MediaUploader(dio);

  final Dio _dio;
  final ApiViewer _viewer;
  final MediaUploader _uploader;

  @override
  Future<List<StoryTrayEntry>> tray() => mapApiErrors(() async {
    final me = await _viewer.me();
    final rows = await fetchAll(_dio, '/api/v1/stories/tray');
    final liveIds = rows.any((r) => r['has_live'] == true)
        ? await _liveStreamsByHost()
        : const <String, String>{};
    final entries = <StoryTrayEntry>[
      for (final row in rows)
        trayEntryFromJson(
          row,
          liveStreamId:
              liveIds[AccountRef.fromJson(mapOf(row['account'])).username],
        ),
    ];
    final live = entries.where((e) => e.kind == StoryTrayKind.live).toList();
    final own = entries.where((e) => e.username == me.username).toList();
    final others = entries
        .where((e) => !live.contains(e) && !own.contains(e))
        .toList();
    return <StoryTrayEntry>[
      ...live,
      if (own.isNotEmpty && own.first.kind != StoryTrayKind.live)
        own.first
      else if (own.isEmpty)
        StoryTrayEntry(
          username: me.username,
          displayName: me.displayName,
          avatarAsset: me.avatar,
          kind: StoryTrayKind.own,
        ),
      ...others,
    ];
  });

  Future<Map<String, String>> _liveStreamsByHost() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/live');
    return <String, String>{
      for (final stream in listOf(response.data?['now']))
        AccountRef.fromJson(mapOf(stream['host'])).username:
            stream['id']! as String,
    };
  }

  @override
  Future<StoryGroup> group(String username) => mapApiErrors(() async {
    final me = await _viewer.me();
    final Response<Map<String, dynamic>> response;
    try {
      response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/profiles/$username/stories',
      );
    } on DioException catch (error) {
      // The API answers 404 for an account with no story up; for the
      // viewer's own that is an empty group, not a failure.
      if (error.response?.statusCode == 404 && username == me.username) {
        return StoryGroup(username: username, items: const <StoryItem>[]);
      }
      rethrow;
    }
    return StoryGroup(
      username: username,
      items: <StoryItem>[
        for (final json in listOf(response.data?['items']))
          storyFromJson(json, viewer: me.username),
      ],
    );
  });

  @override
  Future<void> markSeen(String itemId) => mapApiErrors(
    () => _dio.post<void>(
      '/api/v1/stories/views',
      data: <String, Object?>{
        'ids': <String>[itemId],
      },
    ),
  );

  @override
  Future<PagedPage<StoryViewer>> viewersPage(String itemId, {String? cursor}) =>
      mapApiErrors(() async {
        final page = await fetchPage(
          _dio,
          '/api/v1/stories/$itemId/viewers',
          cursor: cursor,
          limit: 20,
        );
        return PagedPage<StoryViewer>(<StoryViewer>[
          for (final json in page.items) storyViewerFromJson(json),
        ], page.nextCursor);
      });

  @override
  Future<StoryItem> post({
    required String mediaAsset,
    String? caption,
    String? lookPostId,
    StoryAudience audience = StoryAudience.followers,
    void Function(StoryPostStage stage, double? fraction)? onStage,
  }) async {
    final me = await _viewer.me();
    onStage?.call(StoryPostStage.uploading, 0);
    final mediaId = await _uploader.upload(
      UploadSource(mediaAsset),
      kind: 'story',
      onProgress: (fraction) =>
          onStage?.call(StoryPostStage.uploading, fraction),
      onSafetyCheckStarting: () =>
          onStage?.call(StoryPostStage.safetyStarting, null),
      onChecking: () => onStage?.call(StoryPostStage.checking, null),
    );
    final response = await mapApiErrors(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/stories',
        data: <String, Object?>{
          'media_id': mediaId,
          'audience': audience.name,
          if (caption != null && caption.isNotEmpty) 'text_overlay': caption,
          'look_post_id': ?lookPostId,
        },
      ),
    );
    return storyFromJson(response.data!, viewer: me.username);
  }

  @override
  Future<void> reply(String itemId, {String? body, String? reaction}) =>
      mapApiErrors(
        () => _dio.post<void>(
          '/api/v1/stories/$itemId/reply',
          data: <String, Object?>{
            if (body != null && body.isNotEmpty) 'body': body,
            'reaction': ?reaction,
          },
        ),
      );

  @override
  Future<void> delete(String itemId) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/stories/$itemId'));
}
