import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'post.freezed.dart';

/// The designer summary a post carries (web `Post.designer` parity).
@freezed
abstract class PostDesigner with _$PostDesigner {
  const factory PostDesigner({
    required String id,
    required String username,
    required String displayName,

    /// Seed-relative media URL (`/demo/...`) — resolved to an image
    /// provider by `seedMediaImage` (core/utils); `null` renders initials.
    String? avatarUrl,
    @Default(false) bool verified,

    /// The designer's city, for the Discover city filter.
    String? locality,
  }) = _PostDesigner;
}

/// One media page of a post (web `MediaItem` parity, trimmed to what the
/// mobile surfaces render).
@freezed
abstract class PostMedia with _$PostMedia {
  const factory PostMedia({
    required String url,
    required String altText,

    /// Smaller copies of [url] (the API's `variants`), narrowest first; a
    /// slot loads the narrowest that covers it and falls back to [url].
    @Default(<PictureRung>[]) List<PictureRung> rungs,
  }) = _PostMedia;
}

/// A published outfit post (data-model.md §5 POST; web mock seed parity —
/// same ids/captions/counts as `web/src/mocks/seed.ts`).
@freezed
abstract class Post with _$Post {
  const factory Post({
    required String id,
    required PostDesigner designer,
    required String caption,
    required List<String> styleTags,
    required List<PostMedia> media,
    required int likeCount,
    required int commentCount,
    required DateTime createdAt,

    /// The ISO 4217 currency of [basePriceCents]: the designer's own, as the
    /// API stores it.
    required String currency,

    /// Base price in minor units of [currency]; `null` = "quote on request".
    int? basePriceCents,
    @Default(0) int turnaroundDays,

    /// Viewer-scoped engagement (web `viewPost` parity).
    @Default(false) bool liked,
    @Default(false) bool saved,
    @Default(0) int repostCount,
    @Default(0) int saveCount,
    @Default(0) int shareCount,
    @Default(false) bool reposted,

    /// The measurement-snapshot ref a C15 composer post carries when the
    /// attach toggle is ON (M-11: posts carry the fit data this look was
    /// tailored for) — the vault session's id at publish time. Seed
    /// posts and snapshot-less publishes carry `null`.
    String? snapshotSessionId,

    /// The post's 3D garment is ready, so Try On is offered on it (the API's
    /// `try_on_ready`).
    @Default(false) bool tryOnReady,

    /// The garment length in cm the seller gave (`garment_length_cm`).
    double? garmentLengthCm,

    /// The 3D garment's reader saw the photo cut off the hem and no length is
    /// given: the author is asked for it (`garment_length_wanted`).
    @Default(false) bool garmentLengthWanted,

    /// Every picture shows only the back of the garment, so it has no 3D
    /// garment or Try On: the author is asked for a photo of the front
    /// (`front_photo_wanted`).
    @Default(false) bool frontPhotoWanted,

    /// The models tagged in this look.
    @Default(<ModelRef>[]) List<ModelRef> modelTags,

    /// A Reel or a live replay read through the post endpoints (its kind is
    /// `reel` or `replay`): it opens in the Reels player, never Post Detail.
    @Default(false) bool reel,
  }) = _Post;
}
