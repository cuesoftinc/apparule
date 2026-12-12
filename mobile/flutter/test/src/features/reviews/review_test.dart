import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/order.dart';
import 'package:apparule/src/features/reviews/data/review_repository_fake.dart';
import 'package:apparule/src/features/reviews/domain/review.dart';
import 'package:apparule/src/features/reviews/presentation/order_review_section.dart';
import 'package:apparule/src/features/reviews/presentation/review_sheets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

Review review(
  String id, {
  int rating = 5,
  String body = 'The fit was perfect',
  String by = 'tunde.o',
  bool mine = false,
  bool canReply = false,
  ReviewReply? reply,
  String? orderId,
  String? postId,
  DateTime? at,
}) => Review(
  id: id,
  rating: rating,
  body: body,
  reviewer: by,
  createdAt: at ?? DateTime(2026, 12),
  mine: mine,
  canReply: canReply,
  reply: reply,
  orderId: orderId,
  postId: postId,
);

/// Every seeded order of both roles.
Future<List<Order>> _allOrders(OrderRepositoryFake repo) async => <Order>[
  for (final role in OrderRole.values) ...(await repo.ordersPage(role)).items,
];

void main() {
  group('ReviewRepositoryFake follows the API rules', () {
    test('once per order, one reply, three photos, 1 to 5 stars', () async {
      final repo = ReviewRepositoryFake();
      final made = await repo.create('o1', rating: 4, body: ' Lovely ');
      expect(made.body, 'Lovely');
      expect(made.mine, isTrue);
      await expectLater(
        repo.create('o1', rating: 5, body: 'again'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        repo.create('o2', rating: 0, body: 'x'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.create('o2', rating: 6, body: 'x'),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.create('o2', rating: 3, body: '  '),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        repo.create(
          'o2',
          rating: 3,
          body: 'x',
          photoPaths: <String>['a', 'b', 'c', 'd'],
        ),
        throwsA(isA<ArgumentError>()),
      );
      final replied = await repo.reply(made.id, 'Thank you');
      expect(replied.reply?.body, 'Thank you');
      await expectLater(
        repo.reply(made.id, 'twice'),
        throwsA(isA<StateError>()),
      );
    });

    test('the page averages to one decimal and counts each star', () async {
      final repo = ReviewRepositoryFake(
        seed: <Review>[
          review('a'),
          review('b', rating: 4),
          review('c', rating: 4),
        ],
      );
      final page = await repo.page(const DesignerReviews('maisonbisi'));
      expect(page.summary.count, 3);
      expect(page.summary.average, 4.3);
      expect(page.summary.stars, <int>[0, 0, 0, 2, 1]);
      final other = await repo.page(const DesignerReviews('someone.else'));
      expect(other.summary.count, 0);
    });
  });

  group('Review JSON', () {
    test('reads the API review with photos, reply and flags', () {
      final r = Review.fromJson(const <String, dynamic>{
        'id': 'r1',
        'order_id': 'o1',
        'rating': 4,
        'body': 'Great',
        'photos': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'p1',
            'url': 'https://x/p1.jpg',
            'width': 3,
            'height': 4,
          },
        ],
        'reviewer': <String, dynamic>{'username': 'kiki', 'avatar_url': null},
        'reply': <String, dynamic>{
          'body': 'Thanks',
          'created_at': '2026-12-02T10:00:00Z',
        },
        'post_id': null,
        'created_at': '2026-12-01T10:00:00Z',
        'mine': true,
        'can_reply': false,
      });
      expect(r.photos.single.url, 'https://x/p1.jpg');
      expect(r.reply?.body, 'Thanks');
      expect(r.mine, isTrue);
      final page = ReviewPage.fromJson(const <String, dynamic>{
        'summary': <String, dynamic>{
          'average': 4.5,
          'count': 2,
          'stars': <int>[0, 0, 0, 1, 1],
        },
        'items': <Map<String, dynamic>>[],
      });
      expect(page.summary.average, 4.5);
    });
  });

  group('reviews sheet', () {
    testWidgets('shows the rating, each review and the designer reply', (
      tester,
    ) async {
      final repo = ReviewRepositoryFake(
        seed: <Review>[
          review('a'),
          review(
            'b',
            rating: 4,
            by: 'amara.designs',
            reply: ReviewReply(
              body: 'Thank you!',
              createdAt: DateTime(2026, 12, 2),
            ),
          ),
        ],
      );
      await tester.pumpApp(
        const SingleChildScrollView(
          child: ReviewsList(
            scope: DesignerReviews('maisonbisi'),
            designerName: 'maisonbisi',
          ),
        ),
        reviewRepository: repo,
      );
      await tester.pumpAndSettle();
      expect(find.text('4.5'), findsOneWidget);
      expect(find.text('2 Reviews'), findsOneWidget);
      expect(find.text('The fit was perfect'), findsNWidgets(2));
      expect(find.text('Reply from maisonbisi'), findsOneWidget);
      expect(find.text('Thank you!'), findsOneWidget);
      // Reported by anyone but their writer.
      expect(find.text('Report'), findsNWidgets(2));
    });

    testWidgets('no reviews says so', (
      tester,
    ) async {
      await tester.pumpApp(
        const ReviewsList(
          scope: DesignerReviews('maisonbisi'),
          designerName: 'maisonbisi',
        ),
        reviewRepository: ReviewRepositoryFake(),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('No reviews yet'), findsOneWidget);
    });

    testWidgets('your own review has no Report', (tester) async {
      await tester.pumpApp(
        const SingleChildScrollView(
          child: ReviewsList(
            scope: DesignerReviews('maisonbisi'),
            designerName: 'maisonbisi',
          ),
        ),
        reviewRepository: ReviewRepositoryFake(
          seed: <Review>[review('m', mine: true, by: 'kiki')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Report'), findsNothing);
    });

    testWidgets('the entry reads the average and the count', (tester) async {
      await tester.pumpApp(
        const ReviewsEntry(
          scope: LookReviews('p1'),
          designerName: 'maisonbisi',
        ),
        reviewRepository: ReviewRepositoryFake(
          seed: <Review>[review('a', postId: 'p1')],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('5.0'), findsOneWidget);
      expect(find.text('· 1 Review'), findsOneWidget);
    });
  });

  group('order review section', () {
    Future<Order> delivered(OrderRole role) async {
      final repo = OrderRepositoryFake();
      final order = (await _allOrders(repo)).firstWhere(
        (o) => o.status == OrderStatus.delivered,
      );
      return order.copyWith(viewerRole: role);
    }

    testWidgets('the shopper rates a delivered order once', (tester) async {
      tester.view.physicalSize = const Size(1200, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final repo = ReviewRepositoryFake();
      final order = await delivered(OrderRole.customer);
      await tester.pumpApp(
        SingleChildScrollView(child: OrderReviewSection(order: order)),
        reviewRepository: repo,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rate This Order'));
      await tester.pumpAndSettle();
      // Send is off until a star and some words are in.
      await tester.tap(find.bySemanticsLabel('4 out of 5 stars').first);
      await tester.pump();
      await tester.enterText(
        find.byType(EditableText).first,
        'The aso oke finish is beautiful',
      );
      await tester.pump();
      await tester.tap(find.text('Send Review'));
      await tester.pumpAndSettle();
      expect(find.text('Rate This Order'), findsNothing);
      expect(find.text('Your Review'), findsOneWidget);
      expect(find.text('The aso oke finish is beautiful'), findsOneWidget);
      final page = await repo.page(const DesignerReviews('maisonbisi'));
      expect(page.summary.count, 1);
      expect(page.items.single.rating, 4);
    });

    testWidgets('the designer cannot rate, only reply', (tester) async {
      final order = (await delivered(OrderRole.designer)).copyWith(
        review: review('r', canReply: true, orderId: 'o'),
        reviewed: true,
      );
      await tester.pumpApp(
        SingleChildScrollView(child: OrderReviewSection(order: order)),
        reviewRepository: ReviewRepositoryFake(
          seed: <Review>[review('r', canReply: true)],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Rate This Order'), findsNothing);
      expect(find.text('Reply'), findsOneWidget);
    });

    testWidgets('an order not yet delivered shows nothing', (tester) async {
      final repo = OrderRepositoryFake();
      final order = (await _allOrders(repo)).firstWhere(
        (o) =>
            o.status == OrderStatus.shipped ||
            o.status == OrderStatus.inProgress,
      );
      await tester.pumpApp(OrderReviewSection(order: order));
      expect(find.text('Rate This Order'), findsNothing);
    });
  });
}
