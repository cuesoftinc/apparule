import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/orders/domain/thread_message.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// C8 detail — MI-14 timeline (terminal-error rung on the dispute) ·
/// escrow/dispute payment boxes (wired quiet CTAs) · frozen snapshot ·
/// dispute-reason section · thread, both themes. #APR-1042 is the
/// escrow-held happy path; #APR-1018 the dispute-frozen state (canvas
/// C8-dispute narrative).
///
/// Reduced motion: the MI-14 current-dot pulse REPEATS — under full
/// motion `settleThenPrecache` would never settle; the §5 fallback
/// renders the same anatomy statically (connectors fully drawn).
/// The seeded thread with two photo messages after it: three pictures sent
/// by the viewer and five sent to them (four drawn, +1 on the last).
class _ManyPhotosFake extends OrderRepositoryFake {
  _ManyPhotosFake({required super.now});

  static const List<String> _looks = <String>[
    '/social/looks/adaora-corset-gown.jpg',
    '/social/looks/ytc-co-ord.jpg',
    '/social/looks/iyabo-agbada-royal.jpg',
    '/social/looks/adaora-corset-gown.jpg',
    '/social/looks/ytc-co-ord.jpg',
  ];

  @override
  Future<List<ThreadMessage>> messages(String orderId) async {
    final seeded = await super.messages(orderId);
    final at = seeded.last.createdAt;
    return <ThreadMessage>[
      ...seeded,
      ThreadMessage(
        id: 'msg-golden-own',
        orderId: orderId,
        authorId: 'me',
        body: 'Ivory, like these',
        createdAt: at.add(const Duration(minutes: 1)),
        own: true,
        imageUrls: _looks.take(3).toList(),
      ),
      ThreadMessage(
        id: 'msg-golden-theirs',
        orderId: orderId,
        authorId: 'them',
        body: '',
        createdAt: at.add(const Duration(minutes: 2)),
        own: false,
        imageUrls: _looks,
      ),
    ];
  }
}

void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Widget reducedMotion(Widget child) => Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child,
    ),
  );

  themedGoldenTest(
    'OrderDetailScreen seeded',
    fileName: 'order_detail_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'in_progress — escrow held (#APR-1042)',
          child: reducedMotion(
            screenFrame(
              const OrderDetailScreen(orderId: 'req-apr-1042'),
              orderRepository: OrderRepositoryFake(now: () => pinned),
              overrides: <Override>[
                clockProvider.overrideWith(
                  (ref) =>
                      () => pinned,
                ),
              ],
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'disputed — payout frozen (#APR-1018)',
          child: reducedMotion(
            screenFrame(
              const OrderDetailScreen(orderId: 'req-apr-1018'),
              orderRepository: OrderRepositoryFake(now: () => pinned),
              overrides: <Override>[
                clockProvider.overrideWith(
                  (ref) =>
                      () => pinned,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'OrderDetailScreen refund open',
    fileName: 'order_detail_screen_refund_open',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'in_progress, 15 days past due — shopper (#APR-1042)',
          child: reducedMotion(
            screenFrame(
              const OrderDetailScreen(orderId: 'req-apr-1042'),
              orderRepository: OrderRepositoryFake(
                now: () => pinned,
                overdueOrderIds: const <String>{'req-apr-1042'},
              ),
              overrides: <Override>[
                clockProvider.overrideWith(
                  (ref) =>
                      () => pinned,
                ),
              ],
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'in_progress, 15 days past due — designer (#APR-1042)',
          child: reducedMotion(
            screenFrame(
              const OrderDetailScreen(orderId: 'req-apr-1042'),
              orderRepository: OrderRepositoryFake(
                now: () => pinned,
                viewer: 'maisonadaora',
                overdueOrderIds: const <String>{'req-apr-1042'},
              ),
              overrides: <Override>[
                clockProvider.overrideWith(
                  (ref) =>
                      () => pinned,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'OrderDetailScreen thread with several photos',
    fileName: 'order_detail_screen_thread_photos',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'three and five photos in one bubble each (#APR-1042)',
          child: reducedMotion(
            screenFrame(
              const OrderDetailScreen(orderId: 'req-apr-1042'),
              orderRepository: _ManyPhotosFake(now: () => pinned),
              overrides: <Override>[
                clockProvider.overrideWith(
                  (ref) =>
                      () => pinned,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
