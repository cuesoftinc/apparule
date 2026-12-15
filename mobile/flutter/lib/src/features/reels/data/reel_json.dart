import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';

/// Whether a post payload is a Reel: its kind is `reel`, or `replay` for a
/// live replay, which plays in the same player. A payload with no kind is a
/// look.
bool isReelJson(Map<String, dynamic> json) =>
    json['kind'] == 'reel' || json['kind'] == 'replay';

/// One Reel payload as the domain Reel. Reads both shapes the API sends: the
/// `/reels` page (`price` as money) and the feed and post card (`base_price_cents`
/// and `currency`). The poster is the playback poster, then the first media.
Reel reelFromJson(Map<String, dynamic> json) {
  final designer = AccountRef.fromJson(mapOf(json['designer']));
  final playback = mapOf(json['playback']);
  final media = listOf(json['media']);
  final price = mapOf(json['price']);
  final amount =
      (price['amount_minor'] as num?)?.toInt() ??
      (json['base_price_cents'] as num?)?.toInt();
  final currency = price['currency'] as String? ?? json['currency'] as String?;
  return Reel(
    id: json['id'] as String,
    designer: designer.username,
    displayName: designer.displayName,
    avatarAsset: designer.avatar,
    caption: json['caption'] as String? ?? '',
    posterAsset:
        playback['poster_url'] as String? ??
        (media.isEmpty ? '' : media.first['url'] as String? ?? ''),
    videoAsset: playback['state'] == 'ready'
        ? playback['manifest_url'] as String?
        : null,
    durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
    likes: (json['like_count'] as num?)?.toInt() ?? 0,
    comments: (json['comment_count'] as num?)?.toInt() ?? 0,
    reposts: (json['repost_count'] as num?)?.toInt() ?? 0,
    shares: (json['share_count'] as num?)?.toInt() ?? 0,
    saves: (json['save_count'] as num?)?.toInt() ?? 0,
    views: (json['view_count'] as num?)?.toInt() ?? 0,
    createdAt: timeOf(json['created_at']),
    lookPostId: amount == null ? null : json['id'] as String,
    liked: json['liked'] as bool? ?? false,
    reposted: json['reposted'] as bool? ?? false,
    saved: json['saved'] as bool? ?? false,
    tryOnReady: json['try_on_ready'] as bool? ?? false,
    isReplay: json['kind'] == 'replay',
    hostHidden: json['host_hidden'] as bool? ?? false,
    fetchedAt: DateTime.now(),
    lookLabel: amount == null || currency == null
        ? null
        : formatMoney(amount, currency: currency),
  );
}

/// The "reposted by" line of a Reel or post payload: the reposting
/// account's display name, or null when it is not a repost.
String? repostedByOf(Map<String, dynamic> json) {
  final by = mapOf(json['reposted_by']);
  final account = mapOf(by['account']);
  return account['display_name'] as String? ?? account['username'] as String?;
}
