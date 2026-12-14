import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/ads/data/ads_json.dart';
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
    lookLabel: _lookLabel(look),
    viewCount: (json['view_count'] as num?)?.toInt(),
    video: json['kind'] == 'video',
    videoUrl: json['kind'] == 'video' ? media['url'] as String? : null,
    duration: (media['duration_ms'] as num?)?.toInt() == null
        ? null
        : Duration(milliseconds: (media['duration_ms'] as num).toInt()),
    seen: json['seen'] as bool? ?? false,
    isOwn: author.username == viewer,
    fetchedAt: DateTime.now(),
  );
}

/// One tray row as the domain entry; [liveStreamId] is the host's live
/// stream when the row carries the live badge.
StoryTrayEntry trayEntryFromJson(
  Map<String, dynamic> json, {
  String? liveStreamId,
}) {
  final account = AccountRef.fromJson(mapOf(json['account']));
  final sponsored = mapOf(json['sponsored']);
  if (sponsored.isNotEmpty) {
    final ad = servedAdFromJson(sponsored);
    return StoryTrayEntry(
      username: StoryTrayEntry.adKey(ad.serveId),
      displayName: account.displayName,
      avatarAsset: account.avatar,
      kind: StoryTrayKind.unseen,
      ad: ad,
    );
  }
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
    // The tray lists only accounts with a story up, the viewer's included.
    hasStory: json['own'] == true,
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

/// `Teal Kaftan · £72` for a tagged look: the look's caption and its price in
/// its own currency, either alone when the other is missing.
String? _lookLabel(Map<String, dynamic> look) {
  if (look.isEmpty) return null;
  final caption = (look['caption'] as String? ?? '').trim();
  final price = mapOf(look['price']);
  final amount = (price['amount_minor'] as num?)?.toInt();
  final currency = price['currency'] as String?;
  final money = amount == null || currency == null
      ? null
      : formatMoney(amount, currency: currency);
  final parts = <String>[if (caption.isNotEmpty) caption, ?money];
  return parts.isEmpty ? null : parts.join(' · ');
}
