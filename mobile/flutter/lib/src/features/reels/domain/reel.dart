import 'package:flutter/foundation.dart';

/// One Reel (3 to 90 s, 9:16). The video asset is bundled later; until
/// then the poster plays.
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
    this.liked = false,
    this.reposted = false,
    this.audioLabel,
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
  final DateTime createdAt;
  final String? lookPostId;
  final bool liked;
  final bool reposted;

  /// "Original audio · Name"; there is no music library.
  final String? audioLabel;

  Duration get duration => Duration(milliseconds: durationMs);

  Reel copyWith({bool? liked, int? likes, bool? reposted, int? reposts}) =>
      Reel(
        id: id,
        designer: designer,
        displayName: displayName,
        avatarAsset: avatarAsset,
        caption: caption,
        posterAsset: posterAsset,
        videoAsset: videoAsset,
        durationMs: durationMs,
        likes: likes ?? this.likes,
        comments: comments,
        reposts: reposts ?? this.reposts,
        shares: shares,
        views: views,
        createdAt: createdAt,
        lookPostId: lookPostId,
        liked: liked ?? this.liked,
        reposted: reposted ?? this.reposted,
        audioLabel: audioLabel,
      );
}
