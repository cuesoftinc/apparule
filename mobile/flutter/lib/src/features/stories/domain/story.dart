import 'package:flutter/foundation.dart';

/// The kind of a ring in the tray: Live first, then the viewer's own,
/// then unseen, then seen.
enum StoryTrayKind { live, own, unseen, seen }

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
    this.seen = false,
    this.isOwn = false,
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
  final bool seen;
  final bool isOwn;

  bool get sponsored => sponsoredCampaignId != null;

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
    seen: seen ?? this.seen,
    isOwn: isOwn,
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
  });

  final String username;
  final String displayName;
  final String avatarAsset;
  final StoryTrayKind kind;

  /// Set on a Live ring: the stream the ring opens.
  final String? liveStreamId;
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
