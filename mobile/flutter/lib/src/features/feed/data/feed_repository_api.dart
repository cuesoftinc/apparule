import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/ads/data/ads_json.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/reels/data/reel_json.dart';
import 'package:dio/dio.dart';

/// The real home feed over `GET /api/v1/feed` (api.md §2.5): the Following and
/// For You tabs as pages of posts, Reels and sponsored cards. The API pages by
/// cursor; the repository keeps each tab's cursors so the screen can ask for
/// page 0, 1, 2 in turn, and a page past the end is empty.
class FeedRepositoryApi implements FeedRepository {
  FeedRepositoryApi({required this._dio, this.pageSize = 20});

  final Dio _dio;
  final int pageSize;

  /// `cursors[tab][n]` is the cursor that opens page n (page 0 has none).
  final Map<String, List<String?>> _cursors = <String, List<String?>>{};

  @override
  Future<List<FeedItem>> following({int page = 0}) => _page('following', page);

  @override
  Future<List<FeedItem>> forYou({int page = 0}) => _page('for_you', page);

  Future<List<FeedItem>> _page(String tab, int page) => mapApiErrors(() async {
    final cursors = _cursors.putIfAbsent(tab, () => <String?>[null]);
    if (page == 0) {
      cursors
        ..clear()
        ..add(null);
    }
    if (page >= cursors.length) return const <FeedItem>[];
    final result = await fetchPage(
      _dio,
      '/api/v1/feed',
      query: <String, Object?>{'tab': tab},
      cursor: cursors[page],
      limit: pageSize,
    );
    if (cursors.length == page + 1 && result.nextCursor != null) {
      cursors.add(result.nextCursor);
    }
    return <FeedItem>[for (final json in result.items) feedItemFromJson(json)];
  });
}

/// One feed card as the domain item: a post, a Reel, or a sponsored card
/// wrapping either.
FeedItem feedItemFromJson(Map<String, dynamic> json) {
  final isReel = json['kind'] == 'reel';
  final sponsored = mapOf(json['sponsored']);
  if (sponsored.isNotEmpty) {
    final advertiser = AccountRef.fromJson(mapOf(sponsored['advertiser']));
    return FeedSponsoredItem(
      campaignId: sponsored['serve_id']! as String,
      why: advertiser.displayName,
      post: isReel ? null : PostRepositoryApi.postFromJson(json),
      reel: isReel ? reelFromJson(json) : null,
      ad: servedAdFromJson(sponsored),
    );
  }
  final by = repostedByOf(json);
  return isReel
      ? FeedReelItem(reelFromJson(json), repostedBy: by)
      : FeedPostItem(PostRepositoryApi.postFromJson(json), repostedBy: by);
}
