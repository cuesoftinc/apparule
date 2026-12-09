import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reviews of delivered orders (R48): read by designer or by look, written by
/// the verified shopper once per order, answered once by the designer.
abstract class ReviewRepository {
  /// The reviews that show for [scope], newest first, with the rating.
  Future<ReviewPage> page(ReviewScope scope);

  /// The shopper's review of a delivered order. [photoPaths] go up through the
  /// order's review-photo tickets and the safety check.
  Future<Review> create(
    String orderId, {
    required int rating,
    required String body,
    List<String> photoPaths = const <String>[],
  });

  /// The designer's one reply.
  Future<Review> reply(String reviewId, String body);
}

/// Overridden per entrypoint (di.dart).
final reviewRepositoryProvider = Provider<ReviewRepository>(
  (ref) => throw UnimplementedError(
    'reviewRepository must be overridden with a *Fake or *Api implementation',
  ),
);

/// The reviews and rating of one designer or one look.
// ignore: specify_nonobvious_property_types
final reviewsProvider = FutureProvider.autoDispose
    .family<ReviewPage, ReviewScope>(
      (ref, scope) => ref.watch(reviewRepositoryProvider).page(scope),
    );
