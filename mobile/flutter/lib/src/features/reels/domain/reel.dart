import 'package:flutter/foundation.dart';

/// One Reel (3 to 20 s, 9:16). [videoAsset] is the HLS manifest the API
/// serves once the clip is ready; without it the poster shows alone.
@immutable
class Reel {
  const Reel({
    required this.id,
    required this.designer,
    required this.displayName,
    required this.avatarAsset,
    required this.caption,
    required this.posterAsset,
    required this.durationMs,
    required this.likes,
    required this.comments,
    required this.reposts,
    required this.shares,
    required this.createdAt,
    this.videoAsset,
    this.lookPostId,
    this.views = 0,
    this.saves = 0,
    this.liked = false,
    this.reposted = false,
    this.saved = false,
    this.lookLabel,
    this.audioLabel,
    this.tryOnReady = false,
    this.isReplay = false,
    this.hostHidden = false,
    this.fetchedAt,
  });

  final String id;
  final String designer;
  final String displayName;
  final String avatarAsset;
  final String caption;
  final String posterAsset;
  final String? videoAsset;
  final int durationMs;
  final int likes;
  final int comments;
  final int reposts;
  final int shares;
  final int views;
  final int saves;
  final DateTime createdAt;
  final String? lookPostId;
  final bool liked;
  final bool reposted;
  final bool saved;

  /// The look tag text: "Ankara Suit · £85"; null when no look is tagged.
  final String? lookLabel;

  /// "Original audio · Name"; there is no music library.
  final String? audioLabel;

  /// The post's 3D garment is ready, so the Try On pill shows on the Reel.
  final bool tryOnReady;

  /// A live replay, which its host may hide from viewers ([hostHidden]).
  final bool isReplay;
  final bool hostHidden;

  /// When [videoAsset] was read from the server: a signed playlist URL
  /// expires, so a player opened long after reads the Reel again first.
  /// Null for a Reel that never came from the server.
  final DateTime? fetchedAt;

  /// The clock of the player; a payload with no length (a look opened as a
  /// Reel) runs the longest Reel, since a zero clock cannot repeat.
  Duration get duration =>
      Duration(milliseconds: durationMs > 0 ? durationMs : 20000);

  Reel copyWith({
    bool? liked,
    int? likes,
    bool? reposted,
    int? reposts,
    bool? saved,
    int? saves,
    int? shares,
    String? videoAsset,
    DateTime? fetchedAt,
  }) => Reel(
    id: id,
    designer: designer,
    displayName: displayName,
    avatarAsset: avatarAsset,
    caption: caption,
    posterAsset: posterAsset,
    videoAsset: videoAsset ?? this.videoAsset,
    durationMs: durationMs,
    likes: likes ?? this.likes,
    comments: comments,
    reposts: reposts ?? this.reposts,
    shares: shares ?? this.shares,
    views: views,
    saves: saves ?? this.saves,
    createdAt: createdAt,
    lookPostId: lookPostId,
    liked: liked ?? this.liked,
    reposted: reposted ?? this.reposted,
    saved: saved ?? this.saved,
    lookLabel: lookLabel,
    audioLabel: audioLabel,
    tryOnReady: tryOnReady,
    isReplay: isReplay,
    hostHidden: hostHidden,
    fetchedAt: fetchedAt ?? this.fetchedAt,
  );
}
