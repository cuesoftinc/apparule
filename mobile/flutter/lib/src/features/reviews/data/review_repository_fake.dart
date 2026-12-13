import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/reviews/data/review_repository.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';

/// In-memory reviews for the fake flavor, tests and simulators, with the
/// API's rules: 1 to 5 stars, words, up to three photos, one per order, one
/// designer reply, and a hidden review shows nowhere.
class ReviewRepositoryFake implements ReviewRepository {
  ReviewRepositoryFake({
    List<Review>? seed,
    this.designerUsername = 'maisonbisi',
    this.viewer = 'kiki.adeyemi',
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _reviews = <Review>[...?seed];

  /// The designer every review belongs to in the fake.
  final String designerUsername;

  /// Who the fake treats as signed in.
  final String viewer;
  final DateTime Function() _now;
  final List<Review> _reviews;

  @override
  Future<ReviewPage> page(
    ReviewScope scope, {
    String? cursor,
    int limit = 20,
  }) async {
    final shown = <Review>[
      for (final review in _reviews)
        if (switch (scope) {
          DesignerReviews(:final username) => username == designerUsername,
          LookReviews(:final postId) => review.postId == postId,
        })
          review,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final stars = <int>[0, 0, 0, 0, 0];
    var sum = 0;
    for (final review in shown) {
      stars[review.rating - 1] += 1;
      sum += review.rating;
    }
    final paged = pageOfList(shown, cursor, limit: limit);
    return ReviewPage(
      summary: RatingSummary(
        average: shown.isEmpty ? 0 : (sum / shown.length * 10).round() / 10,
        count: shown.length,
        stars: stars,
      ),
      items: paged.items,
      nextCursor: paged.nextCursor,
    );
  }

  @override
  Future<Review> create(
    String orderId, {
    required int rating,
    required String body,
    List<String> photoPaths = const <String>[],
  }) async {
    final text = body.trim();
    if (rating < 1 || rating > 5 || text.isEmpty || text.length > 1000) {
      throw ArgumentError('rating 1-5 and 1-1000 characters');
    }
    if (photoPaths.length > reviewMaxPhotos) {
      throw ArgumentError('a review takes up to 3 photos');
    }
    if (_reviews.any((review) => review.orderId == orderId)) {
      throw StateError('already_reviewed');
    }
    final review = Review(
      id: 'rev-${_reviews.length + 1}',
      orderId: orderId,
      rating: rating,
      body: text,
      reviewer: viewer,
      createdAt: _now(),
      mine: true,
      photos: <ReviewPhoto>[
        for (final (i, path) in photoPaths.indexed)
          ReviewPhoto(id: 'ph-$i', url: path),
      ],
    );
    _reviews.insert(0, review);
    return review;
  }

  @override
  Future<Review> reply(String reviewId, String body) async {
    final at = _reviews.indexWhere((review) => review.id == reviewId);
    if (at < 0) throw StateError('not_found');
    if (_reviews[at].reply != null) throw StateError('already_replied');
    final text = body.trim();
    if (text.isEmpty || text.length > 1000) {
      throw ArgumentError('1-1000 characters');
    }
    return _reviews[at] = _reviews[at].withReply(
      ReviewReply(body: text, createdAt: _now()),
    );
  }
}
