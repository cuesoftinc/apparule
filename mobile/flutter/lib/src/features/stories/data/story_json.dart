import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/stories/domain/story.dart';

/// One story payload as the domain item. A video story shows its poster (the
/// player draws the clip); a photo story shows the photo. [viewer] is the
/// signed-in username, to mark the person's own stories.
StoryItem storyFromJson(Map<String, dynamic> json, {required String viewer}) {
  final author = AccountRef.fromJson(mapOf(json['author']));
  final media = mapOf(json['media']);
  final look = mapOf(json['look']);
  final sponsored = mapOf(json['sponsored']);
  return StoryItem(
    id: json['id'] as String,
    author: author.username,
    displayName: author.displayName,
    avatarAsset: author.avatar,
    mediaAsset:
        (json['kind'] == 'video' ? media['poster_url'] as String? : null) ??
        media['url'] as String? ??
        '',
    createdAt: timeOf(json['created_at']),
    expiresAt: timeOf(json['expires_at']),
    caption: json['text_overlay'] as String?,
    lookPostId: look['post_id'] as String?,
    sponsoredCampaignId: sponsored['serve_id'] as String?,
    seen: json['seen'] as bool? ?? false,
    isOwn: author.username == viewer,
  );
}

/// One tray row as the domain entry; [liveStreamId] is the host's live
/// stream when the row carries the live badge.
StoryTrayEntry trayEntryFromJson(
  Map<String, dynamic> json, {
  String? liveStreamId,
}) {
  final account = AccountRef.fromJson(mapOf(json['account']));
  final kind = switch (json) {
    {'has_live': true} => StoryTrayKind.live,
    {'own': true} => StoryTrayKind.own,
    {'unseen': true} => StoryTrayKind.unseen,
    _ => StoryTrayKind.seen,
  };
  return StoryTrayEntry(
    username: account.username,
    displayName: account.displayName,
    avatarAsset: account.avatar,
    kind: kind,
    liveStreamId: liveStreamId,
  );
}

/// One viewer row as the domain viewer.
StoryViewer storyViewerFromJson(Map<String, dynamic> json) {
  final account = AccountRef.fromJson(mapOf(json['account']));
  return StoryViewer(
    username: account.username,
    displayName: account.displayName,
    avatarAsset: account.avatar,
    seenAt: timeOf(json['viewed_at']),
    reaction: json['reaction'] as String?,
    replied: json['replied'] as bool? ?? false,
  );
}
