import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_json.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:dio/dio.dart';

/// The real Reels calls over `/api/v1` (api.md §2.7): For You and Following,
/// one Reel, like, save, repost, a profile's Reels, and publishing a Reel
/// through the media upload flow.
class ReelRepositoryApi implements ReelRepository {
  ReelRepositoryApi({required Dio dio, MediaUploader? uploader})
    : _dio = dio,
      _uploader = uploader ?? MediaUploader(dio);

  final Dio _dio;
  final MediaUploader _uploader;

  static const int _pageSize = 20;

  Future<PagedPage<Reel>> _page(String path, String? cursor) =>
      mapApiErrors(() async {
        final page = await fetchPage(
          _dio,
          path,
          cursor: cursor,
          limit: _pageSize,
        );
        return PagedPage<Reel>(<Reel>[
          for (final json in page.items) reelFromJson(json),
        ], page.nextCursor);
      });

  @override
  Future<PagedPage<Reel>> reelsPage({
    bool following = false,
    String? cursor,
  }) => _page(following ? '/api/v1/reels/following' : '/api/v1/reels', cursor);

  @override
  Future<Reel> reel(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/posts/$id');
    return reelFromJson(response.data!);
  });

  @override
  Future<Reel> toggleLike(String id) => _toggle(id, 'like', (r) => r.liked);

  @override
  Future<Reel> toggleSave(String id) => _toggle(id, 'save', (r) => r.saved);

  @override
  Future<Reel> countShare(String id) async {
    await mapApiErrors(() => _dio.post<void>('/api/v1/posts/$id/share'));
    return reel(id);
  }

  @override
  Future<Reel> toggleRepost(String id) =>
      _toggle(id, 'repost', (r) => r.reposted);

  Future<Reel> _toggle(String id, String kind, bool Function(Reel) isOn) async {
    final current = await reel(id);
    final path = '/api/v1/posts/$id/$kind';
    await mapApiErrors(
      () => isOn(current) ? _dio.delete<void>(path) : _dio.post<void>(path),
    );
    return reel(id);
  }

  @override
  Future<Reel> post({
    required Duration duration,
    String? posterAsset,
    String? videoPath,
    String? caption,
    Post? look,
    ClipChoices? choices,
    void Function(ReelPostStage stage, double? fraction)? onStage,
  }) async {
    onStage?.call(ReelPostStage.uploading, 0);
    final price = look?.basePriceCents;
    final turnaround = look?.turnaroundDays ?? 0;
    final mediaId = await _uploader.upload(
      UploadSource((videoPath ?? posterAsset)!),
      kind: 'reel',
      choices: choices,
      onProgress: (fraction) =>
          onStage?.call(ReelPostStage.uploading, fraction),
      onSafetyCheckStarting: () =>
          onStage?.call(ReelPostStage.safetyStarting, null),
      onChecking: () => onStage?.call(ReelPostStage.checking, null),
    );
    final response = await mapApiErrors(
      () => _dio.post<Map<String, dynamic>>(
        '/api/v1/posts',
        data: <String, Object?>{
          'kind': 'reel',
          'caption': ?caption,
          'media': <Map<String, Object?>>[
            <String, Object?>{'media_id': mediaId, 'alt_text': caption ?? ''},
          ],
          if (price != null)
            'price': <String, Object?>{
              'amount_minor': price,
              'currency': look!.currency,
            },
          if (turnaround > 0) 'turnaround_days': turnaround,
        },
      ),
    );
    return reelFromJson(response.data!);
  }

  @override
  Future<void> delete(String id) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/posts/$id'));

  @override
  Future<PagedPage<Reel>> viewsPage(String username, {String? cursor}) =>
      _page('/api/v1/profiles/$username/reels', cursor);
}
