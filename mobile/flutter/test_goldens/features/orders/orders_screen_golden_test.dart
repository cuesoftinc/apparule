import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// C8 list — RequestCard rows with state chips + contextual actions,
/// both themes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  themedGoldenTest(
    'OrdersScreen seeded',
    fileName: 'orders_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'lifecycle chips',
          child: screenFrame(
            const OrdersScreen(),
            orderRepository: OrderRepositoryFake(now: () => pinned),
            overrides: <Override>[
              clockProvider.overrideWith(
                (ref) =>
                    () => pinned,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'OrdersScreen paused designer',
    fileName: 'orders_screen_paused',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'designer book, posts paused',
          child: screenFrame(
            const OrdersScreen(),
            orderRepository: OrderRepositoryFake(
              now: () => pinned,
              viewer: 'iyabo.asooke',
            ),
            earningsRepository: EarningsRepositoryFake(
              now: () => pinned,
              viewer: 'iyabo.asooke',
              pausedAt: pinned,
            ),
            overrides: <Override>[
              clockProvider.overrideWith(
                (ref) =>
                    () => pinned,
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
