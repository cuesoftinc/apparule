import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/orders/presentation/request_stepper_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Orders and Request an Outfit on the iPad (C84): the cards in two
/// columns across an iPad mini in portrait and the list beside the open
/// order in landscape; a quoted order as a page in portrait and beside the
/// list in landscape; the requested look beside the first step.
/// Both themes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);
  final clock = <Override>[
    clockProvider.overrideWith(
      (ref) =>
          () => pinned,
    ),
  ];

  GoldenTestScenario orders(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const OrdersScreen(),
      size: size,
      path: '/orders',
      orderRepository: OrderRepositoryFake(now: () => pinned),
      overrides: clock,
    ),
  );

  GoldenTestScenario detail(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const OrderDetailScreen(orderId: 'req-apr-1033'),
      size: size,
      path: '/orders/req-apr-1033',
      orderRepository: OrderRepositoryFake(now: () => pinned),
      overrides: clock,
    ),
  );

  GoldenTestScenario request(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const RequestStepperScreen(postId: 'post-adaora-ivory-mermaid'),
      size: size,
      path: '/request/post-adaora-ivory-mermaid',
      postRepository: PostRepositoryFake(now: () => pinned),
      orderRepository: OrderRepositoryFake(now: () => pinned),
      measurementRepository: MeasurementRepositoryFake(now: () => pinned),
      overrides: clock,
    ),
  );

  themedGoldenTest(
    'OrdersScreen iPad',
    fileName: 'ipad_orders_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[...adaptiveScenarios(orders)],
    ),
  );

  themedGoldenTest(
    'OrderDetailScreen iPad',
    fileName: 'ipad_order_detail_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[...adaptiveScenarios(detail)],
    ),
  );

  themedGoldenTest(
    'RequestStepperScreen iPad',
    fileName: 'ipad_request_stepper_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[...adaptiveScenarios(request)],
    ),
  );
}
