import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/ads/domain/campaign.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';

/// The TEST_MODE list feed: posts from [PostRepository] (the seeded world),
/// a Reel inline after the second card, a repost attribution on the second
/// post, and the sponsored slot from [AdsRepository] after the third card
/// and then one in five (never one of the first three).
class FeedRepositoryFake implements FeedRepository {
  FeedRepositoryFake({
    required this.posts,
    required this.reels,
    required this.ads,
    this.pageSize = 4,
    this.hidden,
  });

  /// The account behind the seeded "Reposted by" row.
  static const ({String username, String name}) reposter = (
    username: 'sartoria.marchetti',
    name: 'Sartoria Marchetti',
  );

  /// Accounts the server hides from the viewer (a block either way): as the
  /// API's attribution does (repository RepostedByFollowed), a hidden
  /// reposter's "Reposted by" row is left out and the post stays.
  final bool Function(String username)? hidden;

  final PostRepository posts;
  final ReelRepository reels;
  final AdsRepository ads;

  /// Posts per page, before the inline Reel and the sponsored slot.
  final int pageSize;

  Future<List<FeedItem>> _page(List<Post> source, int page) async {
    final start = page * pageSize;
    if (start >= source.length) return const <FeedItem>[];
    final slice = source.skip(start).take(pageSize).toList();
    final reelList = (await reels.reelsPage(following: true)).items;
    final ad = await ads.servedFor(AdPlacement.feed);
    final out = <FeedItem>[];
    for (var i = 0; i < slice.length; i++) {
      final overall = start + i;
      out.add(
        FeedPostItem(
          slice[i],
          repostedBy:
              overall == 1 && !(hidden?.call(reposter.username) ?? false)
              ? reposter.name
              : null,
        ),
      );
      if (overall == 1 && reelList.isNotEmpty) {
        out.add(FeedReelItem(reelList.first));
      }
      final position = overall + 1;
      if (ad != null && position >= 3 && (position - 3) % 5 == 0) {
        out.add(
          FeedSponsoredItem(
            campaignId: ad.id,
            why: 'You follow designers like ${ad.name}',
          ),
        );
      }
    }
    return out;
  }

  @override
  Future<List<FeedItem>> following({int page = 0}) async =>
      _page(await posts.homeFeed(), page);

  @override
  Future<List<FeedItem>> forYou({int page = 0}) async {
    final results = await posts.explorePage(query: '', nearMe: false);
    return _page(results.items, page);
  }
}
