import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:flutter/foundation.dart';

/// The kind of a ring in the tray: Live first, then the viewer's own,
/// then unseen, then seen.
enum StoryTrayKind { live, own, unseen, seen }

/// Who sees a story (D67): followers by default, everyone for designers.
enum StoryAudience { followers, everyone }

/// Where a posting story is: the file going up, then the gate judging it.
/// Where a posting is: the file going up, waiting for the safety check to
/// start after a quiet spell, or the gate judging it.
enum StoryPostStage { uploading, safetyStarting, checking }

/// One story item (24 hours; photo 5 s, video its length).
@immutable
class StoryItem {
  const StoryItem({
    required this.id,
    required this.author,
    required this.displayName,
    required this.avatarAsset,
    required this.mediaAsset,
    required this.createdAt,
    required this.expiresAt,
    this.caption,
    this.lookPostId,
    this.sponsoredCampaignId,
    this.lookLabel,
    this.viewCount,
    this.video = false,
    this.videoUrl,
    this.duration,
    this.seen = false,
    this.isOwn = false,
    this.fetchedAt,
  });

  final String id;
  final String author;
  final String displayName;
  final String avatarAsset;
  final String mediaAsset;
  final DateTime createdAt;
  final DateTime expiresAt;
  final String? caption;
  final String? lookPostId;

  /// Set on a sponsored story; the Story Ad frame draws it.
  final String? sponsoredCampaignId;

  /// The tagged look as the chip reads it, such as `Teal Kaftan · £72`.
  final String? lookLabel;

  /// How many accounts saw it; only the author is told.
  final int? viewCount;

  /// A clip: [mediaAsset] is its poster and [duration] its length.
  final bool video;

  /// The clip's file or manifest, when the repository serves one; null
  /// shows the poster alone.
  final String? videoUrl;
  final Duration? duration;
  final bool seen;
  final bool isOwn;

  /// When the server sent this item: [videoUrl] is signed for a while from
  /// then, and the player reads it again once it goes stale. Null on a
  /// local item, whose URL never expires.
  final DateTime? fetchedAt;

  bool get sponsored => sponsoredCampaignId != null;

  /// How long the item plays: 5 s a photo, the clip length a video (SI-1).
  Duration get playFor =>
      video && duration != null ? duration! : const Duration(seconds: 5);

  bool expiredAt(DateTime now) => !expiresAt.isAfter(now);

  StoryItem copyWith({bool? seen}) => StoryItem(
    id: id,
    author: author,
    displayName: displayName,
    avatarAsset: avatarAsset,
    mediaAsset: mediaAsset,
    createdAt: createdAt,
    expiresAt: expiresAt,
    caption: caption,
    lookPostId: lookPostId,
    sponsoredCampaignId: sponsoredCampaignId,
    lookLabel: lookLabel,
    viewCount: viewCount,
    video: video,
    videoUrl: videoUrl,
    duration: duration,
    seen: seen ?? this.seen,
    isOwn: isOwn,
    fetchedAt: fetchedAt,
  );
}

/// One author's items, oldest first.
@immutable
class StoryGroup {
  const StoryGroup({required this.username, required this.items});

  final String username;
  final List<StoryItem> items;

  bool get hasUnseen => items.any((i) => !i.seen);
}

/// One ring of the tray.
@immutable
class StoryTrayEntry {
  const StoryTrayEntry({
    required this.username,
    required this.displayName,
    required this.avatarAsset,
    required this.kind,
    this.liveStreamId,
    this.ad,
    this.hasStory = false,
  });

  /// The key a sponsored group carries in [username]: the viewer's page key
  /// and the route parameter. It never collides with a username.
  static String adKey(String serveId) => 'ad:$serveId';

  /// Set on a sponsored group: what the engine served with it. The group has
  /// no stories of its own; the viewer draws the ad.
  final ServedAd? ad;

  final String username;
  final String displayName;
  final String avatarAsset;
  final StoryTrayKind kind;

  /// Set on a Live ring: the stream the ring opens.
  final String? liveStreamId;

  /// The viewer's own ring: a story of theirs is up.
  final bool hasStory;
}

/// A viewer of an own story.
@immutable
class StoryViewer {
  const StoryViewer({
    required this.username,
    required this.displayName,
    required this.avatarAsset,
    required this.seenAt,
    this.reaction,
    this.replied = false,
  });

  final String username;
  final String displayName;
  final String avatarAsset;
  final DateTime seenAt;
  final String? reaction;
  final bool replied;
}
