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
      orderRepository: OrderRepositoryFake(now: () => pinned),
      overrides: clock,
    ),
  );

  GoldenTestScenario detail(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const OrderDetailScreen(orderId: 'req-apr-1033'),
      size: size,
      orderRepository: OrderRepositoryFake(now: () => pinned),
      overrides: clock,
    ),
  );

  GoldenTestScenario request(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const RequestStepperScreen(postId: 'post-adaora-ivory-mermaid'),
      size: size,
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
      children: <GoldenTestScenario>[
        orders('iPad portrait', const Size(744, 1133)),
        orders('iPad landscape', const Size(1133, 744)),
      ],
    ),
  );

  themedGoldenTest(
    'OrderDetailScreen iPad',
    fileName: 'ipad_order_detail_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        detail('iPad portrait', const Size(744, 1133)),
        detail('iPad landscape', const Size(1133, 744)),
      ],
    ),
  );

  themedGoldenTest(
    'RequestStepperScreen iPad',
    fileName: 'ipad_request_stepper_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        request('iPad portrait', const Size(744, 1133)),
        request('iPad landscape', const Size(1133, 744)),
      ],
    ),
  );
}
