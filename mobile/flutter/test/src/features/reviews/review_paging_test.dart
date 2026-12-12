import 'package:apparule/src/features/reviews/data/review_repository_fake.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/review_sheets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/paged_list_checks.dart';
import '../../../helpers/pump_app.dart';

/// Reads of the list's pages are recorded; the one-review read of the rating
/// is not a page.
class _Reviews extends ReviewRepositoryFake {
  _Reviews(this.probe, List<Review> seed) : super(seed: seed);

  final PageProbe probe;

  @override
  Future<ReviewPage> page(
    ReviewScope scope, {
    String? cursor,
    int limit = 20,
  }) async {
    if (limit > 1) probe.read(cursor);
    return super.page(scope, cursor: cursor, limit: limit);
  }
}

void main() {
  pagedListTests(
    'Reviews',
    open: (tester) async {
      final probe = PageProbe();
      tester.view
        ..physicalSize = const Size(393, 1000)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        const ReviewsList(
          scope: DesignerReviews('maisonbisi'),
          designerName: 'maisonbisi',
        ),
        reviewRepository: _Reviews(probe, <Review>[
          for (var i = 0; i < 45; i++)
            Review(
              id: 'r$i',
              rating: 5,
              body: 'Review $i',
              reviewer: 'tunde.o',
              createdAt: DateTime(2026, 12).subtract(Duration(minutes: i)),
              mine: false,
              canReply: false,
            ),
        ]),
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      return probe;
    },
    row: (i) => 'Review $i',
  );
}
