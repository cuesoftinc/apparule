import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';

/// One card of the list feed: a post, an inline Reel, or a sponsored slot.
sealed class FeedItem {
  const FeedItem();
}

/// A post; [repostedBy] is the display name behind a "Reposted by" row.
class FeedPostItem extends FeedItem {
  const FeedPostItem(this.post, {this.repostedBy});

  final Post post;
  final String? repostedBy;
}

/// A Reel inline (muted autoplay).
class FeedReelItem extends FeedItem {
  const FeedReelItem(this.reel, {this.repostedBy});

  final Reel reel;
  final String? repostedBy;
}

/// A sponsored slot: never one of the first three cards, then one in five
/// (D77). [campaignId] names the ad, [why] feeds Why am I seeing this.
class FeedSponsoredItem extends FeedItem {
  const FeedSponsoredItem({
    required this.campaignId,
    required this.why,
    this.post,
    this.reel,
    this.ad,
  });

  final String campaignId;
  final String why;
  final Post? post;
  final Reel? reel;

  /// What the engine served with the card: the serve id, the advertiser and
  /// the call to action. Null on the sample feed.
  final ServedAd? ad;
}
