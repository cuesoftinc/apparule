import 'package:flutter/foundation.dart' show immutable;

/// One photo on a review.
@immutable
class ReviewPhoto {
  const ReviewPhoto({
    required this.id,
    required this.url,
    this.width = 0,
    this.height = 0,
  });

  factory ReviewPhoto.fromJson(Map<String, dynamic> json) => ReviewPhoto(
    id: json['id'] as String,
    url: json['url'] as String,
    width: (json['width'] as num?)?.toInt() ?? 0,
    height: (json['height'] as num?)?.toInt() ?? 0,
  );

  final String id;
  final String url;
  final int width;
  final int height;
}

/// The designer's one reply under a review.
@immutable
class ReviewReply {
  const ReviewReply({required this.body, required this.createdAt});

  final String body;
  final DateTime createdAt;
}

/// A verified shopper's rating of one delivered order (R48): 1 to 5 stars,
/// words, up to three photos, and the designer's one reply.
@immutable
class Review {
  const Review({
    required this.id,
    required this.rating,
    required this.body,
    required this.reviewer,
    required this.createdAt,
    this.photos = const <ReviewPhoto>[],
    this.reply,
    this.orderId,
    this.postId,
    this.mine = false,
    this.canReply = false,
  });

  factory Review.fromJson(Map<String, dynamic> json) {
    final reply = json['reply'] as Map<String, dynamic>?;
    return Review(
      id: json['id'] as String,
      orderId: json['order_id'] as String?,
      postId: json['post_id'] as String?,
      rating: (json['rating'] as num).toInt(),
      body: json['body'] as String? ?? '',
      photos: <ReviewPhoto>[
        for (final photo
            in (json['photos'] as List<dynamic>? ?? <dynamic>[])
                .cast<Map<String, dynamic>>())
          ReviewPhoto.fromJson(photo),
      ],
      reviewer:
          (json['reviewer'] as Map<String, dynamic>)['username'] as String,
      reply: reply == null
          ? null
          : ReviewReply(
              body: reply['body'] as String,
              createdAt: DateTime.parse(reply['created_at'] as String),
            ),
      createdAt: DateTime.parse(json['created_at'] as String),
      mine: json['mine'] as bool? ?? false,
      canReply: json['can_reply'] as bool? ?? false,
    );
  }

  final String id;
  final String? orderId;
  final String? postId;

  /// 1 to 5.
  final int rating;
  final String body;
  final List<ReviewPhoto> photos;
  final String reviewer;
  final ReviewReply? reply;
  final DateTime createdAt;

  /// The viewer wrote it.
  final bool mine;

  /// The viewer is the designer and has not replied yet.
  final bool canReply;

  Review withReply(ReviewReply reply) => Review(
    id: id,
    orderId: orderId,
    postId: postId,
    rating: rating,
    body: body,
    photos: photos,
    reviewer: reviewer,
    reply: reply,
    createdAt: createdAt,
    mine: mine,
  );
}

/// The average to one decimal, the count and how many gave 1 to 5 stars.
@immutable
class RatingSummary {
  const RatingSummary({
    required this.average,
    required this.count,
    this.stars = const <int>[0, 0, 0, 0, 0],
  });

  factory RatingSummary.fromJson(Map<String, dynamic> json) => RatingSummary(
    average: (json['average'] as num).toDouble(),
    count: (json['count'] as num).toInt(),
    stars: <int>[
      for (final n in (json['stars'] as List<dynamic>)) (n as num).toInt(),
    ],
  );

  final double average;
  final int count;
  final List<int> stars;
}

/// A page of reviews with the rating over all of them.
@immutable
class ReviewPage {
  const ReviewPage({
    required this.summary,
    required this.items,
    this.nextCursor,
  });

  factory ReviewPage.fromJson(Map<String, dynamic> json) => ReviewPage(
    summary: RatingSummary.fromJson(json['summary'] as Map<String, dynamic>),
    items: <Review>[
      for (final item
          in (json['items'] as List<dynamic>).cast<Map<String, dynamic>>())
        Review.fromJson(item),
    ],
    nextCursor: json['next_cursor'] as String?,
  );

  final RatingSummary summary;
  final List<Review> items;

  /// The cursor of the next page, null on the last.
  final String? nextCursor;
}

/// Where reviews are read: one designer's profile or one look.
@immutable
sealed class ReviewScope {
  const ReviewScope();
}

@immutable
class DesignerReviews extends ReviewScope {
  const DesignerReviews(this.username);

  final String username;

  @override
  bool operator ==(Object other) =>
      other is DesignerReviews && other.username == username;

  @override
  int get hashCode => Object.hash('designer', username);
}

@immutable
class LookReviews extends ReviewScope {
  const LookReviews(this.postId);

  final String postId;

  @override
  bool operator ==(Object other) =>
      other is LookReviews && other.postId == postId;

  @override
  int get hashCode => Object.hash('look', postId);
}

/// What the review form and the API hold to.
const int reviewMaxPhotos = 3;
const int reviewMaxChars = 1000;
