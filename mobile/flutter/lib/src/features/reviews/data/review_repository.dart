import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reviews of delivered orders (R48): read by designer or by look, written by
/// the verified shopper once per order, answered once by the designer.
abstract class ReviewRepository {
  /// One page of the reviews that show for [scope], newest first, with the
  /// rating of all of them.
  Future<ReviewPage> page(ReviewScope scope, {String? cursor, int limit = 20});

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

/// The rating of one designer or one look.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final reviewSummaryProvider = FutureProvider.autoDispose
    .family<RatingSummary, ReviewScope>(
      (ref, scope) async =>
          (await ref.watch(reviewRepositoryProvider).page(scope, limit: 1))
              .summary,
    );

/// The reviews of one designer or one look, in pages.
class ReviewsNotifier extends PagedNotifier<Review> {
  ReviewsNotifier(this.scope);

  final ReviewScope scope;

  @override
  Future<PagedPage<Review>> fetchPage(String? cursor) async {
    final page = await ref
        .read(reviewRepositoryProvider)
        .page(scope, cursor: cursor);
    return PagedPage<Review>(page.items, page.nextCursor);
  }

  @override
  Object keyOf(Review item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final reviewsProvider = AsyncNotifierProvider.autoDispose
    .family<ReviewsNotifier, PagedState<Review>, ReviewScope>(
      ReviewsNotifier.new,
    );
